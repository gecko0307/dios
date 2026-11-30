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
module ulib.math.impl_fmod;

import ulib.core.traits;
import ulib.math.ieee;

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
