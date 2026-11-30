; impl_fma.s
bits 64
default rel

section .text

global _fmaImplSimd
global _fmafImplSimd

; double fma(double x, double y, double z)
; SysV x86-64 ABI:
; xmm0 = x, xmm1 = y, xmm2 = z
; xmm0 = result
_fmaImplSimd:
    vfmadd213sd xmm0, xmm1, xmm2
    ret

; float fmaf(float x, float y, float z)
; xmm0 = x, xmm1 = y, xmm2 = z
; xmm0 = result
_fmafImplSimd:
    vfmadd213ss xmm0, xmm1, xmm2
    ret
