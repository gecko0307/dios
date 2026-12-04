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

import ulib.sys.dios.cpu;
import ulib.core.traits;

// Implementation based on x86_64 FMA3
extern(C) double _fmaImplSimd(double x, double y, double z) pure nothrow @nogc;
extern(C) float _fmafImplSimd(float x, float y, float z) pure nothrow @nogc;

/*
 * Software fallback for `fma`.
 * The `double` path is not fused: it is plain `x*y+z`, so
 * callers must not rely on single-rounding semantics.
 */
pragma(inline, true)
T _fmaImplSoft(T)(T x, T y, T z) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    static if (is(T == float))
        return cast(float)(cast(double)x * cast(double)y + cast(double)z);
    else
        return x * y + z;
}

pragma(inline, true)
T _fmaImpl(T)(T x, T y, T z) nothrow @nogc
    if (isFloatingPoint!T)
{
    if (cpuFeatures & SIMD_FMA3)
    {
        static if (is(T == float))
            return _fmafImplSimd(x, y, z);
        else
            return _fmaImplSimd(x, y, z);
    }
    else
        return _fmaImplSoft(x, y, z);
}
