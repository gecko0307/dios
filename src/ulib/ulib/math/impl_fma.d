/*
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the software
to the public domain. We make this dedication for the benefit of the
public at large and to the detriment of our heirs and successors.
We intend this dedication to be an overt act of relinquishment in 
perpetuity of all present and future rights to this software under
copyright law.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR
OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

For more information, please refer to <https://unlicense.org>
*/
module ulib.math.impl_fma;

import ulib.core.traits;
import ulib.dios.sys;

// Implementation based on x86_64 FMA3
extern(C) double _fmaImplSimd(double x, double y, double z) pure nothrow @nogc;
extern(C) float _fmafImplSimd(float x, float y, float z) pure nothrow @nogc;

/*
 * Software fallback for `fma`.
 * The `double` path is not fused: it is plain `x*y+z`, so
 * callers must not rely on single-rounding semantics. A hardware FMA3 path
 * (`_fmaImplSimd` / `_fmafImplSimd`) is available in the tree but is not
 * dispatched to, because enabling AVX requires the kernel's context switch
 * to use XSAVE/XRSTOR instead of FXSAVE.
 */
pragma(inline, true)
T _fmaImpl(T)(T x, T y, T z) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    static if (is(T == float))
        return cast(float)(cast(double)x * cast(double)y + cast(double)z);
    else
        return x * y + z;
}
