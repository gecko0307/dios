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

private
{
    // 2Sum: s + e == a + b exactly (e is the rounding error), no branching.
    pragma(inline, true)
    void twoSum(T)(T a, T b, out T s, out T e) pure nothrow @nogc
    {
        s = a + b;
        T bb = s - a;
        e = (a - (s - bb)) + (b - bb);
    }

    // 2Prod via FMA if available, else Dekker's splitting (Veltkamp).
    pragma(inline, true)
    void twoProd(T)(T a, T b, out T p, out T e) pure nothrow @nogc
    {
        p = a * b;
        // Veltkamp split, 27 bits for double (53 = 27 + 26).
        enum T splitter = 134217729.0; // 2^27 + 1
        T ca = splitter * a;
        T ah = ca - (ca - a);
        T al = a - ah;
        T cb = splitter * b;
        T bh = cb - (cb - b);
        T bl = b - bh;
        e = ((ah * bh - p) + ah * bl + al * bh) + al * bl;
    }
}

pragma(inline, true)
T _fmaImpl(T)(T x, T y, T z) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    // TODO: a ucpuinfo syscall to retrieve CPU extensions
    // and use _fmaImplSimd/_fmafImplSimd if FMA3 is supported.
    // This will require modifications in context switching in the kernel.
    
    static if (is(T == float))
        return cast(float)(cast(double)x * cast(double)y + cast(double)z);
    else static if (is(T == double))
    {
        // Exact product as a double-double (p, e).
        T p, e;
        twoProd(x, y, p, e);
        // Add z to the double-double (p, e) with TwoSum.
        T s, t;
        twoSum(p, z, s, t);
        // Renormalise (s, t + e) and round to nearest double.
        return s + (t + e);
    }
    else
        return x * y + z;
}
