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
module ulib.math.impl_ldexp;

import ulib.libc.errno;
import ulib.libc.string;

pragma(inline, true)
double _ldexpImpl(double x, int exp) nothrow @nogc
{
    if (x == 0.0 || x != x || x == double.infinity || exp == 0)
        return x;

    ulong bits = *cast(ulong*)&x;
    //memcpy(&bits, &x, bits.sizeof);

    const ulong sign_mask = 0x8000000000000000UL;
    const ulong exp_mask  = 0x7FF0000000000000UL;
    const ulong frac_mask = 0x000FFFFFFFFFFFFFUL;
    const int exp_bias = 1023;

    ulong sign = bits & sign_mask;
    int e = (int)((bits & exp_mask) >> 52);
    ulong frac = bits & frac_mask;

    // Subnormal, multiply by 2^54
    if (e == 0)
    {
        x *= 18014398509481984.0; // 2^54
        bits = *cast(ulong*)&x;
        //memcpy(&bits, &x, bits.sizeof);
        e = (int)((bits & exp_mask) >> 52);
        frac = bits & frac_mask;
        exp -= 54;
    }

    // Overflow guard
    if (exp > 3000)
    {
        errno = ERANGE;
        return sign ? -double.infinity : double.infinity;
    }
    if (exp < -3000)
    {
        errno = ERANGE;
        return sign ? -0.0 : 0.0;
    }

    e += exp;

    if (e >= 2047)
    {
        errno = ERANGE;
        return sign ? -double.infinity : double.infinity;
    }

    if (e > 0)
    {
        bits = sign | (cast(ulong)e << 52) | frac;
        x = *cast(double*)&bits;
        //memcpy(&x, &bits, x.sizeof);
        return x;
    }
    
    e += 54;
    if (e <= 0)
    {
        errno = ERANGE;
        return sign ? -0.0 : 0.0;
    }

    bits = sign | (cast(ulong)e << 52) | frac;
    //memcpy(&x, &bits, x.sizeof);
    x = *cast(double*)&bits;
    return x * 5.5511151231257827e-17; // 2^-54
}
