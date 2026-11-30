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
import ulib.math.ieee;
public
{
    import ulib.math.impl_signbit;
    import ulib.math.impl_copysign;
    import ulib.math.impl_abs;
    import ulib.math.impl_fabs;
    import ulib.math.impl_fmod;
    import ulib.math.impl_remquo;
    import ulib.math.impl_fma;
    import ulib.math.impl_fmaxmin;
    import ulib.math.impl_fdim;
    import ulib.math.impl_sqrt;
    import ulib.math.impl_cbrt;
    import ulib.math.impl_trig;
    import ulib.math.impl_rint;
}

alias signbit = _signbitImpl;
alias copysign = _copysignImpl;
alias abs = _absImpl;
alias fabs = _fabsImpl;
alias fmod = _fmodImpl;

T remainder(T)(T x, T y) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return _remquoImpl(x, y, null);
}

alias remquo = _remquoImpl;
alias fma = _fmaImpl;
alias fmax = _fmaxImpl;
alias fmin = _fminImpl;
alias fdim = _fdimImpl;
alias sqrt = _sqrtImpl;
alias cbrt = _cbrtImpl;
alias sin = _sinImpl;
alias cos = _cosImpl;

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

alias rint = _rintImpl;
