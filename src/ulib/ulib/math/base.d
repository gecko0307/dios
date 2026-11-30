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

/**
 * Elementary math functions.
 */
module ulib.math.base;

import ulib.core.traits;
import ulib.math.constants;

version(X86)
    version = UseX87Math;
version(X86_64)
    version = UseX87Math;

/// Returns true is the input is NaN.
pragma(inline, true)
bool isNaN(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return x != x;
}

/// Returns true is the input is infinity.
pragma(inline, true)
int isInfinity(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return !isNaN(x) && isNaN(x - x);
}

private
{
    template SignLayout(T)
    {
        static if (T.mant_dig == 24) // IEEE binary32
        {
            alias Word = uint;
            enum size_t index = 0;
            enum Word mask = 0x8000_0000;
        }
        else static if (T.mant_dig == 53) // IEEE binary64
        {
            alias Word = ulong;
            enum size_t index = 0;
            enum Word mask = 0x8000_0000_0000_0000;
        }
        else static if (T.mant_dig == 64) // x87 80-bit extended (always little-endian)
        {
            alias Word = ushort; // sign lives in the top bit of bytes 8..9
            enum size_t index = 4;
            enum Word mask = 0x8000;
        }
        else static if (T.mant_dig == 113) // IEEE binary128
        {
            alias Word = ushort;
            version (LittleEndian) enum size_t index = 7;
            else                   enum size_t index = 0;
            enum Word mask = 0x8000;
        }
        else
            static assert(0, "copysign: unsupported floating-point format " ~ T.stringof);
    }

    union Bits(T)
    {
        T value;
        SignLayout!T.Word[T.sizeof / SignLayout!T.Word.sizeof] word;
    }

    SignLayout!T.Word getBits(T)(T x) pure nothrow @nogc
    {
        Bits!T b;
        b.value = x;
        return b.word[SignLayout!T.index];
    }

    T fromBits(T)(SignLayout!T.Word bits) pure nothrow @nogc
    {
        Bits!T b;
        b.word[SignLayout!T.index] = bits;
        return b.value;
    }
}

pragma(inline, true)
bool signbit(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    if (__ctfe)
        // NaN sign isn't observable at CTFE
        return x < 0 || (x == 0 && 1 / x < 0);

    alias L = SignLayout!T;
    Bits!T b;
    b.value = x;
    return (b.word[L.index] & L.mask) != 0;
}

pragma(inline, true)
T _copysignImpl(T, R)(T mag, R sgn) pure nothrow @nogc
    if (isFloatingPoint!T && isFloatingPoint!R)
{
    immutable(bool) neg = signbit(sgn);

    if (__ctfe)
        return signbit(mag) == neg ? mag : -mag;

    alias L = SignLayout!T;
    Bits!T b;
    b.value = mag;
    if (neg)
        b.word[L.index] |= L.mask;
    else
        b.word[L.index] &= cast(L.Word) ~L.mask;
    return b.value;
}

T copysign(T, R)(T mag, R sgn) pure nothrow @nogc
    if (isFloatingPoint!T && isFloatingPoint!R)
{
    return _copysignImpl(mag, sgn);
}

pragma(inline, true)
T _absImpl(T)(T x) pure nothrow @nogc
{
    return (x > 0.0) ? x : -x;
}

pragma(inline, true)
T abs(T)(T n) pure nothrow @nogc
{
    return _absImpl(x);
}

pragma(inline, true)
T _fabsImpl(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    if (__ctfe)
        return signbit(x) ? -x : x;

    alias L = SignLayout!(typeof(x));
    Bits!(typeof(x)) b;
    b.value = x;
    b.word[L.index] &= cast(L.Word) ~L.mask;
    return b.value;
}

T fabs(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return _fabsImpl(x);
}

T fmax(T)(T x, T y) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    if (x != x) return y;
    if (y != y) return x;
    if (x == y) return signbit(x) ? y : x;
    return x > y ? x : y;
}

T fmin(T)(T x, T y) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    if (x != x) return y;
    if (y != y) return x;
    if (x == y) return signbit(x) ? x : y;
    return x < y ? x : y;
}

pragma(inline, true)
T _fmodImpl(T)(T x, T y, int* quotient = null)
    pure nothrow @nogc
    if (isFloatingPoint!T)
{
    static assert(T.mant_dig == 24 || T.mant_dig == 53,
        "fmod: unsupported floating-point format " ~ T.stringof);

    alias U = SignLayout!T.Word;

    enum int fracBits = T.mant_dig - 1;
    enum int bias = T.max_exp - 1;
    enum int minExp = 1 - bias;
    enum int wordBits = U.sizeof * 8;

    enum U SIGN_MASK = cast(U)1 << (wordBits - 1);
    enum U EXP_MASK =
        ((cast(U)1 << (wordBits - fracBits - 1)) - 1) << fracBits;
    enum U FRAC_MASK = (cast(U)1 << fracBits) - 1;
    enum U HIDDEN = cast(U)1 << fracBits;
    enum U QNAN = EXP_MASK | (HIDDEN >> 1);

    U ix = getBits(x);
    U iy = getBits(y);

    U signX = ix & SIGN_MASK;
    U signY = iy & SIGN_MASK;

    if (quotient !is null)
        *quotient = 0;

    ix &= ~SIGN_MASK;
    iy &= ~SIGN_MASK;

    // NaN, infinity dividend or zero divisor.
    if (ix >= EXP_MASK || iy == 0 || iy > EXP_MASK)
        return fromBits!T(QNAN);

    // Infinite divisor.
    if (iy == EXP_MASK)
        return x;

    // Zero dividend or |x| < |y|.
    if (ix < iy)
        return x;

    bool negativeQuotient = signX != signY;

    // Equal magnitudes.
    if (ix == iy)
    {
        if (quotient !is null)
            *quotient = negativeQuotient ? -1 : 1;

        return fromBits!T(signX);
    }

    int ex;
    int ey;

    // Normalize dividend.
    if (ix < HIDDEN)
    {
        ex = minExp;

        while ((ix & HIDDEN) == 0)
        {
            ix <<= 1;
            ex--;
        }
    }
    else
    {
        ex = cast(int)(ix >> fracBits) - bias;
    }

    ix = (ix & FRAC_MASK) | HIDDEN;

    // Normalize divisor.
    if (iy < HIDDEN)
    {
        ey = minExp;

        while ((iy & HIDDEN) == 0)
        {
            iy <<= 1;
            ey--;
        }
    }
    else
    {
        ey = cast(int)(iy >> fracBits) - bias;
    }

    iy = (iy & FRAC_MASK) | HIDDEN;

    // Binary long division.
    // Only the lowest three quotient bits are accumulated.
    int q = 0;

    while (ex > ey)
    {
        bool bit = ix >= iy;

        if (bit)
            ix -= iy;

        q = ((q << 1) | cast(int)bit) & 7;

        ix <<= 1;
        ex--;
    }

    // Final quotient bit.
    bool bit = ix >= iy;

    if (bit)
        ix -= iy;

    q = ((q << 1) | cast(int)bit) & 7;

    if (quotient !is null)
        *quotient = negativeQuotient ? -q : q;

    // Exact division.
    if (ix == 0)
        return fromBits!T(signX);

    // Normalize remainder.
    while ((ix & HIDDEN) == 0)
    {
        ix <<= 1;
        ex--;
    }

    // Reconstruct IEEE 754 representation.
    if (ex > minExp)
    {
        ix = (ix & FRAC_MASK) |
             (cast(U)(ex + bias) << fracBits);
    }
    else
    {
        ix >>= cast(uint)(minExp - ex);
    }

    ix |= signX;

    return fromBits!T(ix);
}

T fmod(T)(T x, T y) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return _fmodImpl(x, y);
}

pragma(inline, true)
T _remainderImpl(T)(T x, T y) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return _remquoImpl!T(x, y, null);
}

T remainder(T)(T x, T y) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return _remainderImpl(x, y);
}

pragma(inline, true)
T _remquoImpl(T)(T x, T y, int* quo) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    int q;
    T r = _fmodImpl(x, y, &q);

    if (quo !is null)
        *quo = q;

    // NaN, infinity, zero remainder.
    alias U = SignLayout!T.Word;

    enum int wordBits = U.sizeof * 8;
    enum U SIGN_MASK = cast(U)1 << (wordBits - 1);

    U ir = getBits(r);
    U iy = getBits(y) & ~SIGN_MASK;

    if ((ir & ~SIGN_MASK) == 0 ||
        (ir & ~SIGN_MASK) >=
            (((cast(U)1 << (wordBits - T.mant_dig)) - 1)
                << (T.mant_dig - 1)))
        return r;

    T ar = fromBits!T(ir & ~SIGN_MASK);
    T ay = fromBits!T(iy);

    T twice = ar + ar;

    bool quotientOdd = (q & 1) != 0;

    if (twice > ay || (twice == ay && quotientOdd))
    {
        bool negative =
            ((getBits(x) ^ getBits(y)) & SIGN_MASK) != 0;

        if (quo !is null)
            *quo += negative ? -1 : 1;

        if (ir & SIGN_MASK)
            return r + ay;

        return r - ay;
    }

    return r;
}

T remquo(T)(T x, T y, int* quo) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return _remquoImpl(x, y, quo);
}

// Current rounding mode (round-half-even by default).
T rint(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    enum T M = 1 / T.epsilon;
    if (!(fabs(x) < M)) return x;
    T r = (x >= 0) ? (x + M) - M : (x - M) + M; // signed, so directed modes work
    return copysign(r, x); // keeps -0.0
}

T sqrt(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    version(UseX87Math)
    {
        T result;
        
        static if (isSingleFloat!T)
        {
            asm pure nothrow @nogc
            {
                fld dword ptr x;
                fsqrt;
                fstp dword ptr result;
            }
        }
        else
        {
            asm pure nothrow @nogc
            {
                fld qword ptr x;
                fsqrt;
                fstp qword ptr result;
            }
        }
        
        return result;
    }
    else
    {
        double z = cast(double)(x > 1.0) ? x * 0.5 : x + 1.0;
        for (uint i = 1; i <= 10; i++)
        {
            z -= (z * z - x) / (2.0 * z);
        }
        return cast(T)z;
    }
}

T cbrt(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    enum OneOverThree = 1.0 / 3.0;
    if (x < 0) return -cbrt(-x);
    if (isNaN(x) || isInfinity(x)) return x;
    if (x == 0) return 0;
    T a = sqrt(x);
    T b = T.infinity;
    while (a < b)
    {
        b = a;
        a = (2.0 * a + (x / (b * b))) * OneOverThree;
    }
    return a;
}

// x = n*pi/2 + (y0 + y1), |y0| <= pi/4. Returns n mod 4.
// Accurate for |x| < 2^20 * pi/2 (~1.6e6); beyond that you need Payne-Hanek.
private int reducePio2(double x, out double y0, out double y1) pure nothrow @nogc
{
    enum double invpio2 = 6.36619772367581382433e-01,
                pio2_1  = 1.57079632673412561417e+00,   // first 33 bits of pi/2
                pio2_2  = 6.07710050630396597660e-11,   // next 33 bits
                pio2_2t = 2.02226624879595063154e-21,
                pio2_3  = 2.02226624871116645580e-21,   // next 33 bits
                pio2_3t = 8.47842766036889956997e-32;

    immutable double fn = rint(x * invpio2);
    double r = x - fn * pio2_1; // exact
    double t = r;
    double w = fn * pio2_2;
    r = t - w;
    w = fn * pio2_2t - ((t - r) - w);
    t = r;
    w = fn * pio2_3;
    r = t - w;
    w = fn * pio2_3t - ((t - r) - w);
    y0 = r - w;
    y1 = (r - y0) - w;
    return cast(int)(cast(long) fn & 3);
}

// sin(x + y) for |x| <= pi/4; y is a tiny correction term (the tail of the reduced argument)
pragma(inline, true)
private double sinKernel(double x, double y) pure nothrow @nogc
{
    enum double S1 = -1.66666666666666324348e-01, S2 =  8.33333333332248946124e-03,
                S3 = -1.98412698298579493134e-04, S4 =  2.75573137070700676789e-06,
                S5 = -2.50507602534068634195e-08, S6 =  1.58969099521155010221e-10;
    immutable double z = x * x;
    immutable double v = z * x;
    immutable double r = S2 + z * (S3 + z * (S4 + z * (S5 + z * S6)));
    return x - ((z * (0.5 * y - v * r) - y) - v * S1);
}

pragma(inline, true)
private double cosKernel(double x, double y) pure nothrow @nogc
{
    enum double C1 =  4.16666666666666019037e-02, C2 = -1.38888888888741095749e-03,
                C3 =  2.48015872894767294178e-05, C4 = -2.75573143513906633035e-07,
                C5 =  2.08757232129817482790e-09, C6 = -1.13596475577881948265e-11;
    immutable double z  = x * x;
    immutable double r  = z * (C1 + z * (C2 + z * (C3 + z * (C4 + z * (C5 + z * C6)))));
    immutable double hz = 0.5 * z;
    immutable double w  = 1.0 - hz;
    return w + (((1.0 - w) - hz) + (z * r - x * y));
}

T sin(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    double xd = x;
    double ax = fabs(xd);

    if (ax < 0x1p-27)
        return cast(T)xd; // +-0 (sign kept) and tiny x
    if (!(ax < double.infinity))
        return cast(T)(xd - xd); // NaN, +-inf -> NaN

    double y0, y1;
    switch (reducePio2(xd, y0, y1))
    {
        case 0:  return cast(T)  sinKernel(y0, y1);
        case 1:  return cast(T)  cosKernel(y0, y1);
        case 2:  return cast(T) -sinKernel(y0, y1);
        default: return cast(T) -cosKernel(y0, y1);
    }
}

T cos(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    double xd = x;
    double ax = fabs(xd);

    if (ax < 0x1p-27)
        return 1;
    if (!(ax < double.infinity))
        return cast(T)(xd - xd); // NaN, +-inf -> NaN

    double y0, y1;
    switch (reducePio2(xd, y0, y1))
    {
        case 0:  return cast(T)  cosKernel(y0, y1);
        case 1:  return cast(T) -sinKernel(y0, y1);
        case 2:  return cast(T) -cosKernel(y0, y1);
        default: return cast(T)  sinKernel(y0, y1);
    }
}

pragma(inline, true)
T tan(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return sin(x) / cos(x);
}

pragma(inline, true)
T asin(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return atan2(x, sqrt(1.0 - x * x));
}

pragma(inline, true)
T acos(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return atan2(sqrt(1.0 - x * x), x);
}

T atan(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    // Implementation from Algol 60
    const T        R1 =  0x1.9310cfe85307cp+3;
    const T        R2 = -0x1.58beca04f1805p+6;
    const T        R3 = -0x1.46d547fed8a3dp+0;
    const T        R4 = -0x1.57bd961f06c89p-4;
    const T        S1 =  0x1.b189e39236635p+4;
    const T        S2 =  0x1.a3b86f7830dc0p+2;
    const T        S3 =  0x1.1273f9e5eff20p+1;
    const T        S4 =  0x1.44831dafbf542p+0;
    const T       RT3 =  0x1.bb67ae8584caap+0;
    const T     PIBY6 =  0x1.0c152382d7365p-1;
    const T   PIBY2M1 =  0x1.243f6a8885a30p-1;
    const T     RT3M1 =  0x1.76cf5d0b09955p-1;
    const T TANPIBY12 =  0x1.126145e9ecd56p-2;
    const T       ONE =  0x1.0000000000000p+0;

    double XX1, XSQ, CONSTANT = 0.0;
    int SIGN = 0, INV = 0;

    if (x < 0) { SIGN = 1; XX1 = -x; } else XX1 = x;
    if (XX1 > ONE) { XX1 = 1.0 / XX1; INV = 1; }
    if (XX1 > TANPIBY12) { XX1 = (RT3M1 * XX1 - 1.0 + XX1) / (XX1 + RT3); CONSTANT = PIBY6; }

    XSQ = XX1 * XX1;
    XX1 = XX1 * (R1 / (XSQ + S1 + R2 / (XSQ + S2 + R3 / (XSQ + S3 + R4 / (XSQ + S4)))));
    XX1 = XX1 + CONSTANT;

    if (INV) XX1 = 1.0 - XX1 + PIBY2M1;
    if (SIGN) XX1 = -XX1;
     
    return XX1;
}

T atan2(T)(T y, T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    if (x > 0)
        return atan(y / x);
    else if (x < 0 && y >= 0)
        return atan(y / x) + PI;
    else if (x < 0 && y < 0)
        return atan(y / x) - PI;
    else if (x == 0 && y > 0)
        return HALFPI;
    else if (x == 0 && y < 0)
        return -HALFPI;
    else
        return 0; // Undefined
}
