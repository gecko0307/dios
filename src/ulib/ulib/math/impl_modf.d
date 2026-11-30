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
module ulib.math.impl_modf;

import ulib.core.traits;
import ulib.math.impl_trunc;
import ulib.math.impl_copysign;

pragma(inline, true)
T _modfImpl(T)(T x, T* iptr) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    if (x != x) // NaN
    {
        *iptr = x;
        return x;
    }
    if (x == T.infinity || x == -T.infinity) // fractional part of an infinity is a signed zero
    {
        *iptr = x;
        return _copysignImpl(cast(T) 0, x);
    }
    immutable T i = _truncImpl(x);
    *iptr = i;
    return _copysignImpl(x - i, x); // re-attach x's sign in case the subtraction landed on 0
}
