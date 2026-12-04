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
module ulib.math.impl_log;

import ulib.core.traits;
import ulib.math.ieee;

private:

// Splits finite x > 0 into m * 2^e; returns m
pragma(inline, true)
double splitLog(T)(T x, out int e) pure nothrow @nogc
{
    union DBits
    {
        double d;
        ulong u;
    }
    
    e = 0;
    static if (T.max_exp > 1024) // real wider than double: rescale into double's range
    {
        while (x > 0x1p+1000L) { x *= 0x1p-1000L; e += 1000; }
        while (x < 0x1p-1000L) { x *= 0x1p+1000L; e -= 1000; }
    }
    DBits b;
    b.d = x;
    if ((b.u >> 52) == 0) // subnormal double
    {
        b.d *= 0x1p54;
        e -= 54;
    }
    e += cast(int)(b.u >> 52) - 1023;
    b.u = (b.u & 0x000F_FFFF_FFFF_FFFF) | 0x3FF0_0000_0000_0000; // m in [1, 2)
    double m = b.d;
    if (m > 1.4142135623730951) { m *= 0.5; e += 1; }
    return m;
}

// dk * ln2 + log(1 + f) for f in [sqrt(2)/2 - 1, sqrt(2) - 1]
pragma(inline, true)
double logKernel(double f, double dk) pure nothrow @nogc
{
    enum double ln2_hi = 6.93147180369123816490e-01,
                ln2_lo = 1.90821492927058770002e-10,
                Lg1 = 6.666666666666735130e-01, Lg2 = 3.999999999940941908e-01,
                Lg3 = 2.857142874366239149e-01, Lg4 = 2.222219843214978396e-01,
                Lg5 = 1.818357216161805012e-01, Lg6 = 1.531383769920937332e-01,
                Lg7 = 1.479819860511658591e-01;

    immutable double s    = f / (2.0 + f);
    immutable double z    = s * s;
    immutable double w    = z * z;
    immutable double t1   = w * (Lg2 + w * (Lg4 + w * Lg6));
    immutable double t2   = z * (Lg1 + w * (Lg3 + w * (Lg5 + w * Lg7)));
    immutable double R    = t2 + t1;
    immutable double hfsq = 0.5 * f * f;

    if (dk == 0)
        return f - (hfsq - s * (hfsq + R));
    return dk * ln2_hi - ((hfsq - (s * (hfsq + R) + dk * ln2_lo)) - f);
}

public:

pragma(inline, true)
T _logImpl(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    if (x != x)            return x; // NaN
    if (x < 0)             return T.nan;
    if (x == 0)            return -T.infinity; // +-0
    if (x == T.infinity)   return x;

    int e;
    double m = splitLog(x, e);
    return cast(T)logKernel(m - 1.0, e);
}

pragma(inline, true)
T _log2Impl(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    enum double LOG2E = 1.44269504088896340736;

    if (x != x)            return x;
    if (x < 0)             return T.nan;
    if (x == 0)            return -T.infinity;
    if (x == T.infinity)   return x;

    int e;
    immutable double m = splitLog(x, e);
    // m == 1 for powers of two, so those come out as the exact integer e
    return cast(T)(e + logKernel(m - 1.0, 0) * LOG2E);
}

pragma(inline, true)
T _log10Impl(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    enum double ivln10     = 4.34294481903251816668e-01,
                log10_2hi  = 3.01029995663611771306e-01,
                log10_2lo  = 3.69423907715893078616e-13;

    if (x != x)            return x;
    if (x < 0)             return T.nan;
    if (x == 0)            return -T.infinity;
    if (x == T.infinity)   return x;

    int e;
    immutable double m = splitLog(x, e);
    immutable double lm = logKernel(m - 1.0, 0);
    return cast(T)(e * log10_2hi + (e * log10_2lo + lm * ivln10));
}
