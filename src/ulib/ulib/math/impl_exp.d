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
module ulib.math.impl_exp;

import ulib.core.traits;
import ulib.math.constants;
import ulib.math.impl_floor;
import ulib.math.impl_ldexp;

pragma(inline, true)
T _expImpl(T)(T x) nothrow @nogc
    if (isFloatingPoint!T)
{
    if (x != x) return x;
    if (x == T.infinity) return T.infinity;
    if (x == -T.infinity) return 0.0;

    if (x > 709.78271289338399) return T.infinity;
    if (x < -745.13321910194120) return 0.0;

    int n = cast(int)_floorImpl(x * INVLN2 + 0.5);

    enum T LN2_HI = 6.93147180559945309417e-01; 
    enum T LN2_LO = 2.31904681384629955841e-17; 

    T r = x - cast(T)n * LN2_HI - cast(T)n * LN2_LO;

    enum T P1 = 1.666666666666666019037e-01;
    enum T P2 = -2.777777777701559338421e-03;
    enum T P3 = 6.613756321437934361115e-05;
    enum T P4 = -1.653390220546525153900e-06;
    enum T P5 = 4.138136797057238460428e-08;

    T t = r * r;
    T c = r - t * (P1 + t * (P2 + t * (P3 + t * (P4 + t * P5))));
    T sum = 1.0 - ((r * c) / (c - 2.0) - r);

    return cast(T)_ldexpImpl(cast(double)sum, n);
}

// exp2: 2^x = e^(x ln2)
pragma(inline, true)
T _exp2Impl(T)(T x) nothrow @nogc
    if (isFloatingPoint!T)
{
    return _expImpl(x * cast(T)LN2);
}
