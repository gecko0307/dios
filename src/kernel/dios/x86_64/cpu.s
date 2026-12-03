; -------------------------
; CPU-level primitives: descriptor table loading, MSRs, cpuid, interrupt
; flag helpers and the interrupt entry stubs.
; -------------------------
bits 64

global sseEnable
global fpuUseXsave
global gdtFlush
global idtLoad
global tssLoad
global cpuReadCR3
global cpuWriteCR3
global cpuReadCR4
global cpuWriteCR4
global cpuXgetbv0
global cpuXsetbv0
global cpuReadMsr
global cpuWriteMsr
global cpuCpuid
global cpuReadCr2
global cpuIrqSave
global cpuIrqRestore
global cpuSti
global cpuCli
global cpuHlt
global cpuTripleFault
global syscallEntryAddress
global syscallSetStack
global userJump
global taskSwitch
global taskTrampolineAddress
global isrStubAddress

extern isrDispatch
extern syscallDispatch
extern taskFirstRun

; ---------------------------------------------------------------------------
; Saving the state of the FPU and vector registers of interrupted code.
; Without AVX this is FXSAVE (x87, XMM0-15: 512 bytes, 16-byte aligned). FXSAVE does not
; know the upper halves of the YMM registers, so once AVX is on (fpuUseXsave, called by
; simdInit) XSAVE with the enabled components (XCR0) is used instead: 832 bytes with
; x87, SSE and AVX, 64-byte aligned. FPU_AREA is what is reserved for both (cpu.d checks that
; the CPU does not want more).
; ---------------------------------------------------------------------------
%define FPU_AREA 1088

; Saves the state to [rsp], which must be 64-byte aligned. Clobbers rax and rdx.
%macro FPU_SAVE 0
    cmp byte [rel fpu_use_xsave], 0
    je %%legacy
    ; XSAVE only writes XSTATE_BV of the 64 byte header that follows the legacy 512 bytes. The rest
    ; has to be zero for XRSTOR (otherwise #GP), and the buffer is whatever the stack held before.
    mov qword [rsp + 512], 0
    mov qword [rsp + 520], 0
    mov qword [rsp + 528], 0
    mov qword [rsp + 536], 0
    mov qword [rsp + 544], 0
    mov qword [rsp + 552], 0
    mov qword [rsp + 560], 0
    mov qword [rsp + 568], 0
    mov eax, [rel fpu_xcr0]
    mov edx, [rel fpu_xcr0 + 4]
    xsave [rsp]
    vzeroupper                      ; the kernel uses legacy SSE: dirty upper halves would make it slow
    jmp %%done
%%legacy:
    fxsave [rsp]
%%done:
%endmacro

; Loads the state saved by FPU_SAVE from [rsp]. Clobbers rax and rdx.
%macro FPU_RESTORE 0
    cmp byte [rel fpu_use_xsave], 0
    je %%legacy
    mov eax, [rel fpu_xcr0]
    mov edx, [rel fpu_xcr0 + 4]
    xrstor [rsp]
    jmp %%done
%%legacy:
    fxrstor [rsp]
%%done:
%endmacro

section .text

; void fpuUseXsave(ulong xcr0)
fpuUseXsave:
    mov [rel fpu_xcr0], rdi
    mov byte [rel fpu_use_xsave], 1
    ret

; void sseEnable()
sseEnable:
    mov rax, cr0
    btr rax, 2              ; CR0.EM = 0 (no x87 emulation)
    bts rax, 1              ; CR0.MP = 1
    mov cr0, rax
    mov rax, cr4
    or rax, 0x600           ; OSFXSR (bit 9) | OSXMMEXCPT (bit 10)
    mov cr4, rax
    fninit
    ret

; void gdtFlush(const void* gdtr)
; Loads the GDT, then reloads every segment register: CS through a far
; return, the data selectors directly. Layout (see gdt.d):
;   0x08 kernel code, 0x10 kernel data
gdtFlush:
    lgdt [rdi]
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    xor eax, eax            ; FS/GS: null selector (bases are set via MSRs later)
    mov fs, ax
    mov gs, ax
    pop rax                 ; return address
    push qword 0x08         ; new CS
    push rax                ; new RIP
    retfq

; void idtLoad(const void* idtr)
idtLoad:
    lidt [rdi]
    ret

; void cpuTripleFault() - last-resort reset: load an empty IDT, then raise an
; exception. With no handler the #UD escalates to #DF and then a triple fault,
; which makes the chipset reset the machine. Never returns.
cpuTripleFault:
    cli
    sub rsp, 16
    mov word [rsp], 0
    mov qword [rsp + 2], 0
    lidt [rsp]
    ud2
.hang:
    hlt
    jmp .hang

; ---------------------------------------------------------------------------
; Ring 3 support
;
; SYSCALL convention (user side): rax = number, rdi/rsi/rdx = arguments, result
; in rax; rcx and r11 are clobbered (hardware). SFMASK clears IF/TF/DF, so the
; handler starts with interrupts off on the running task's kernel stack
; (sys_kstack_top, switched together with TSS.rsp0 by the scheduler).
; ---------------------------------------------------------------------------

; void* syscallEntryAddress()
syscallEntryAddress:
    lea rax, [rel syscallEntry]
    ret

; void syscallSetStack(ulong top)
syscallSetStack:
    mov [rel sys_kstack_top], rdi
    ret

syscallEntry:
    mov [rel sys_user_rsp], rsp
    mov rsp, [rel sys_kstack_top]
    push qword [rel sys_user_rsp]   ; user RSP
    push rcx                        ; user RIP
    push r11                        ; user RFLAGS
    push rbp                        ; (callee-saved: it is how we find the frame again below)
    mov rbp, rsp
    ; The program's x87/SSE/AVX state (the math library uses it) must survive the call: kernel
    ; code uses SSE freely, and the task may be switched out for a long time inside the
    ; call. Kept on this task's own kernel stack, so every task has its own copy.
    ; The arguments wait in registers that the call below clobbers anyway (r8-r11 are free now).
    mov r8, rdi
    mov r9, rsi
    mov r10, rdx
    mov r11, rax
    sub rsp, FPU_AREA
    and rsp, -64
    FPU_SAVE
    ; syscallDispatch(nr, a0, a1, a2)
    mov rdi, r11
    mov rsi, r8
    mov rdx, r9
    mov rcx, r10
    cld
    call syscallDispatch
    mov r11, rax                    ; the result
    FPU_RESTORE
    mov rax, r11
    mov rsp, rbp
    pop rbp
    pop r11
    pop rcx
    pop rsp                         ; back on the user stack
    o64 sysret

; void userJump(ulong entry, ulong userStackTop, ulong arg0)   - never returns
; Drops to ring 3 with an iretq frame (interrupts on). Used once per task, by
; taskFirstRun(), on the task's own kernel stack.
userJump:
    ; A new program starts with a clean FPU/SSE state, not whatever the last task left.
    fninit
    sub rsp, 8
    mov dword [rsp], 0x1F80         ; MXCSR default: all exceptions masked
    ldmxcsr [rsp]
    add rsp, 8
    cmp byte [rel fpu_use_xsave], 0
    je .noavx
    vzeroall                        ; including the upper halves of the YMM registers
.noavx:
    xorps xmm0, xmm0
    xorps xmm1, xmm1
    xorps xmm2, xmm2
    xorps xmm3, xmm3
    xorps xmm4, xmm4
    xorps xmm5, xmm5
    xorps xmm6, xmm6
    xorps xmm7, xmm7
    xorps xmm8, xmm8
    xorps xmm9, xmm9
    xorps xmm10, xmm10
    xorps xmm11, xmm11
    xorps xmm12, xmm12
    xorps xmm13, xmm13
    xorps xmm14, xmm14
    xorps xmm15, xmm15
    mov rax, rdx
    push qword 0x1B                 ; SS  = user data | 3
    push rsi                        ; RSP
    push qword 0x202                ; RFLAGS: IF
    push qword 0x23                 ; CS  = user code | 3
    push rdi                        ; RIP
    mov rdi, rax                    ; arg0 reaches the program in rdi
    xor eax, eax
    xor ebx, ebx
    xor ecx, ecx
    xor edx, edx
    xor esi, esi
    xor ebp, ebp
    xor r8d, r8d
    xor r9d, r9d
    xor r10d, r10d
    xor r11d, r11d
    xor r12d, r12d
    xor r13d, r13d
    xor r14d, r14d
    xor r15d, r15d
    iretq

; void taskSwitch(ulong* saveSp, ulong newSp)
; Kernel context switch: park the callee-saved registers on the current stack,
; store the stack pointer in *saveSp, continue on the stack newSp. Everything
; else (caller-saved registers, SSE state) is the caller's business: a task is
; only ever switched out inside a call to this routine, or inside an interrupt
; whose frame (isr_common) holds the full state.
taskSwitch:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov [rdi], rsp
    mov rsp, rsi
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; A new task's first "return" from taskSwitch lands here (see taskCreate).
taskTrampoline:
    and rsp, -16
    call taskFirstRun
.hang:
    hlt
    jmp .hang

; void* taskTrampolineAddress()
taskTrampolineAddress:
    lea rax, [rel taskTrampoline]
    ret

; void tssLoad(ushort selector)
tssLoad:
    mov ax, di
    ltr ax
    ret

; ulong cpuReadCR3()
cpuReadCR3:
    mov rax, cr3
    ret

; void cpuWriteCR3(ulong pml4_phys)
cpuWriteCR3:
    mov rax, rdi
    and rax, 0xFFFFFFFFFFFFF000
    mov cr3, rax
    ret

; ulong cpuReadCR4()
cpuReadCR4:
    mov rax, cr4
    ret

; void cpuWriteCR4(ulong value)
cpuWriteCR4:
    mov cr4, rdi
    ret

; ulong cpuXgetbv0()
cpuXgetbv0:
    xor ecx, ecx
    xgetbv
    shl rdx, 32
    or rax, rdx
    ret

; void cpuXsetbv0(ulong value)
cpuXsetbv0:
    xor ecx, ecx
    mov rax, rdi
    mov rdx, rdi
    shr rdx, 32
    xsetbv
    ret

; ulong cpuReadMsr(uint msr)
cpuReadMsr:
    mov ecx, edi
    rdmsr
    shl rdx, 32
    or rax, rdx
    ret

; void cpuWriteMsr(uint msr, ulong value)
cpuWriteMsr:
    mov ecx, edi
    mov rax, rsi
    mov rdx, rsi
    shr rdx, 32
    wrmsr
    ret

; void cpuCpuid(uint leaf, uint subleaf, uint* out)   out = {eax, ebx, ecx, edx}
cpuCpuid:
    push rbx
    mov eax, edi
    mov ecx, esi
    mov r8, rdx
    cpuid
    mov [r8], eax
    mov [r8 + 4], ebx
    mov [r8 + 8], ecx
    mov [r8 + 12], edx
    pop rbx
    ret

; ulong cpuReadCr2()
cpuReadCr2:
    mov rax, cr2
    ret

; ulong cpuIrqSave()  - returns RFLAGS, interrupts are disabled afterwards
cpuIrqSave:
    pushfq
    pop rax
    cli
    ret

; void cpuIrqRestore(ulong flags)  - re-enables interrupts only if they were on
cpuIrqRestore:
    test edi, 0x200
    jz .done
    sti
.done:
    ret

cpuSti:
    sti
    ret

cpuCli:
    cli
    ret

; Enable interrupts and halt in one go: STI holds interrupts off for one
; more instruction, so an IRQ cannot slip in between and be missed until the
; next one.
cpuHlt:
    sti
    hlt
    ret

; void* isrStubAddress(uint vector)
isrStubAddress:
    mov edi, edi
    lea rax, [rel isr_stub_table]
    mov rax, [rax + rdi * 8]
    ret

; ---------------------------------------------------------------------------
; Interrupt stubs. One per vector; each normalises the stack to
;   [vector][error code][RIP][CS][RFLAGS][RSP][SS]
; (pushing a dummy error code where the CPU does not) and joins isr_common.
; Vectors with a hardware error code: 8, 10, 11, 12, 13, 14, 17, 21, 29, 30.
; ---------------------------------------------------------------------------
%assign i 0
%rep 256
isr_stub_ %+ i:
%if (i == 8) || (i == 10) || (i == 11) || (i == 12) || (i == 13) || (i == 14) || (i == 17) || (i == 21) || (i == 29) || (i == 30)
%else
    push qword 0
%endif
    push qword i
    jmp isr_common
%assign i i+1
%endrep

; Frame seen by D (see InterruptFrame in idt.d): r15 is at the lowest address.
isr_common:
    push rax
    push rcx
    push rdx
    push rbx
    push rbp
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    cld                     ; the interrupted code may have been in the middle of a backwards memmove
    mov rbx, rsp            ; callee-saved: survives the call
    sub rsp, FPU_AREA       ; compiled D code freely uses SSE, so the interrupted code's
    and rsp, -64            ; FPU/vector state must be preserved (rax and rdx are saved above)
    FPU_SAVE

    mov rdi, rbx            ; InterruptFrame*
    call isrDispatch

    FPU_RESTORE
    mov rsp, rbx

    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rbp
    pop rbx
    pop rdx
    pop rcx
    pop rax
    add rsp, 16             ; vector + error code
    iretq

section .rodata
align 8
isr_stub_table:
%assign i 0
%rep 256
    dq isr_stub_ %+ i
%assign i i+1
%endrep

section .data
align 8
fpu_xcr0:         dq 0              ; the state components that FPU_SAVE saves with XSAVE (XCR0)
fpu_use_xsave:    db 0              ; XSAVE instead of FXSAVE (set by fpuUseXsave)

section .bss
align 8
sys_kstack_top:   resq 1
sys_user_rsp:     resq 1
