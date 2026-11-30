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
import ulib.math.ieee;

private struct UInt128
{
    ulong hi;
    ulong lo;
}

private pragma(inline, true)
UInt128 _fmaMul64(ulong x, ulong y) pure nothrow @nogc
{
    enum ulong MASK32 = 0xFFFFFFFFUL;

    ulong x0 = x & MASK32;
    ulong x1 = x >> 32;

    ulong y0 = y & MASK32;
    ulong y1 = y >> 32;

    ulong p00 = x0 * y0;
    ulong p01 = x0 * y1;
    ulong p10 = x1 * y0;
    ulong p11 = x1 * y1;

    ulong middle =
        (p00 >> 32) +
        (p01 & MASK32) +
        (p10 & MASK32);

    UInt128 result;

    result.lo = (p00 & MASK32) | (middle << 32);
    result.hi = p11 + (p01 >> 32) + (p10 >> 32) +
                (middle >> 32);

    return result;
}

private struct FmaParts
{
    ulong mantissa;
    int exponent;
    bool sign;
    bool zero;
    bool special;
    bool nan;
}

private pragma(inline, true)
FmaParts _fmaDecompose(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    alias U = SignLayout!T.Word;

    enum int fracBits = T.mant_dig - 1;
    enum int bias = T.max_exp - 1;
    enum U SIGN_MASK = cast(U)1 << (U.sizeof * 8 - 1);
    enum U FRAC_MASK = (cast(U)1 << fracBits) - 1;
    enum U EXP_MASK =
        ((cast(U)1 << (U.sizeof * 8 - fracBits - 1)) - 1)
        << fracBits;
    enum U HIDDEN = cast(U)1 << fracBits;

    U bits = getBits(x);

    FmaParts result;
    result.sign = (bits & SIGN_MASK) != 0;

    U expField = (bits & EXP_MASK) >> fracBits;
    U fraction = bits & FRAC_MASK;

    // Infinity or NaN.
    if (expField == (EXP_MASK >> fracBits))
    {
        result.special = true;
        result.nan = fraction != 0;
        return result;
    }

    // Zero.
    if (expField == 0 && fraction == 0)
    {
        result.zero = true;
        return result;
    }

    result.mantissa = fraction;

    if (expField == 0)
    {
        // Subnormal: normalize the significand.
        result.exponent = 1 - bias - fracBits;

        while ((result.mantissa & HIDDEN) == 0)
        {
            result.mantissa <<= 1;
            result.exponent--;
        }
    }
    else
    {
        // Normal number.
        result.mantissa |= HIDDEN;
        result.exponent =
            cast(int)expField - bias - fracBits;
    }

    // Shift the significand left to reserve a guard bit.
    result.mantissa <<= 1;
    result.exponent--;

    return result;
}

private pragma(inline, true)
FmaParts _fmaNormalize(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    FmaParts result = _fmaDecompose(x);

    if (!result.zero && !result.special)
    {
        result.mantissa <<= 1;
        result.exponent--;
    }

    return result;
}

private struct FmaAligned
{
    ulong rhi;
    ulong rlo;
    ulong zhi;
    ulong zlo;
    int exponent;
}

private FmaAligned _fmaAlign(
    UInt128 product,
    int exponent,
    FmaParts z) pure nothrow @nogc
{
    FmaAligned result;

    result.rhi = product.hi;
    result.rlo = product.lo;
    result.exponent = exponent;

    int d = z.exponent - exponent;

    if (d > 0)
    {
        if (d < 64)
        {
            // Shift z left.
            result.zlo = z.mantissa << d;
            result.zhi = z.mantissa >> (64 - d);
        }
        else
        {
            // Shift z left by 64, then shift the product right.
            result.zlo = 0;
            result.zhi = z.mantissa;

            result.exponent = z.exponent - 64;
            d -= 64;

            if (d == 0)
            {
                // No further shift.
            }
            else if (d < 64)
            {
                ulong sticky =
                    (result.rlo << (64 - d)) != 0 ? 1UL : 0UL;

                result.rlo =
                    (result.rhi << (64 - d)) |
                    (result.rlo >> d) |
                    sticky;

                result.rhi >>= d;
            }
            else
            {
                // All product bits are discarded; preserve sticky.
                result.rhi = 0;
                result.rlo = 1;
            }
        }
    }
    else
    {
        result.zhi = 0;
        d = -d;

        if (d == 0)
        {
            result.zlo = z.mantissa;
        }
        else if (d < 64)
        {
            ulong sticky =
                (z.mantissa << (64 - d)) != 0 ? 1UL : 0UL;

            result.zlo = (z.mantissa >> d) | sticky;
        }
        else
        {
            // z is shifted out completely; preserve sticky.
            result.zlo = 1;
        }
    }

    return result;
}

private struct FmaSum
{
    ulong hi;
    ulong lo;
    int exponent;
    bool sign;
    bool highNonzero;
}

private FmaSum _fmaAdd(
    FmaAligned a,
    bool productSign,
    bool zSign) pure nothrow @nogc
{
    FmaSum result;

    result.hi = a.rhi;
    result.lo = a.rlo;
    result.exponent = a.exponent;
    result.sign = productSign;

    if (productSign == zSign)
    {
        // Same signs: add magnitudes.
        result.lo += a.zlo;
        ulong carry = result.lo < a.zlo ? 1UL : 0UL;

        result.hi += a.zhi + carry;
        result.highNonzero = true;
    }
    else
    {
        // Different signs: subtract magnitudes.
        ulong oldLo = result.lo;

        result.lo -= a.zlo;
        ulong borrow = oldLo < result.lo ? 1UL : 0UL;

        result.hi = result.hi - a.zhi - borrow;

        // If the result is negative, convert it to magnitude.
        if ((result.hi >> 63) != 0)
        {
            result.lo = 0UL - result.lo;
            result.hi = 0UL - result.hi - (result.lo != 0 ? 1UL : 0UL);
            result.sign = !result.sign;
        }

        result.highNonzero = result.hi != 0;
    }

    return result;
}
