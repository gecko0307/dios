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
module ulib.math.impl_remquo;

import ulib.core.traits;
import ulib.math.ieee;
import ulib.math.impl_fmod;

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
