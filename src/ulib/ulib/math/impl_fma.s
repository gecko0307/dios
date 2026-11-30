; impl_fma.s
bits 64
default rel

section .text

global fma
global fmaf

; double fma(double x, double y, double z)
; SysV x86-64 ABI:
; xmm0 = x, xmm1 = y, xmm2 = z
; xmm0 = result
fma:
    vfmadd213sd xmm0, xmm1, xmm2
    ret

; float fmaf(float x, float y, float z)
; xmm0 = x, xmm1 = y, xmm2 = z
; xmm0 = result
fmaf:
    vfmadd213ss xmm0, xmm1, xmm2
    ret
