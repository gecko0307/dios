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
module ulib.math.impl_pow;

import ulib.core.traits;
import ulib.math.constants;
import ulib.math.impl_copysign;
import ulib.math.impl_floor;
import ulib.math.impl_exp;
import ulib.math.impl_fabs;
import ulib.math.impl_fma;
import ulib.math.impl_log;
import ulib.math.utils;

private:

/*
 * x^n for finite x > 0 and integer n >= 1, by square-and-multiply.
 * Pure FP arithmetic (no casts to integers), exact while n < 2^mant_dig.
 */
pragma(inline, true)
T powSmallInt(T)(T x, T n) pure nothrow @nogc
{
    T r = 1;
    while (n >= 1)
    {
        T h = _floorImpl(n * 0.5);
        if (n != h * 2)
            r *= x;
        x *= x; // may overflow/underflow, which is harmless here
        n = h;
    }
    return r;
}

public:

pragma(inline, true)
T _powImpl(T)(T x, T y) nothrow @nogc
    if (isFloatingPoint!T)
{
    // Evaluate in double for the extra precision
    static if (is(T == float))
        alias FT = double;
    else
        alias FT = T;
    
    enum FT inf = FT.infinity;
    enum FT LN2 = 0.693147180559945309417232121458176568L;

    // IEEE 754 / C99 special cases
    if (y == 0 || x == 1) return 1; // even if the other one is NaN
    if (x != x || y != y) return T.nan;

    FT ax = _fabsImpl(x);
    FT ay = _fabsImpl(y);
    bool yInt = _floorImpl(y) == y; // also true for +-inf
    bool yOdd = isOddInteger(y);

    if (ay == inf)
    {
        if (ax == 1) return 1; // pow(-1, +-inf)
        return ((ax < 1) == (y > 0)) ? cast(FT)0 : inf;
    }
    if (ax == inf)
    {
        bool negOdd = x < 0 && yOdd;
        if (y > 0) return negOdd ? -inf : inf;
        return negOdd ? _copysignImpl(cast(FT)0, cast(FT) -1) : cast(FT)0;
    }
    if (x == 0) // +-0 base
    {
        if (y < 0) return yOdd ? _copysignImpl(inf, x) : inf;
        return yOdd ? x : cast(FT)0; // keeps the sign of the zero
    }
    if (x < 0 && !yInt)
        return T.nan;

    // magnitude: |x| ^ y
    FT r = 0;
    bool done = false;

    // Small integer exponents: square-and-multiply is exact whenever the result is.
    if (yInt && ay <= 64)
    {
        r = powSmallInt(ax, ay);
        if (y < 0) r = 1 / r;
        done = (r != 0 && r != inf);   // on overflow/underflow use the general path,
    }                                  // which handles the range edges properly

    // General case: 2^(y * log2|x|)
    if (!done)
    {
        FT l = _log2Impl(ax);
        FT p = y * l;
        r = _exp2Impl(p);
        if (_fabsImpl(p) < T.max_exp)           // skip when the result is inf/0/subnormal
            r *= 1 + _fmaImpl(y, l, -p) * LN2;  // fold back the rounding error of y*l
    }

    return (x < 0 && yOdd) ? -r : r;
}
