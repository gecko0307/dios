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
module ulib.math.ieee;

import ulib.core.traits;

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

/// 
pragma(inline, true)
int isFinite(T)(T x) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return !isNaN(x) && !isNaN(x - x);
}

///
pragma(inline, true)
bool isSubnormal(T)(T x) @nogc nothrow
{
    static if (is(T == float))
    {
        uint bits = *cast(uint*)&x;
        return (bits & 0x7F800000u) == 0 &&
               (bits & 0x007FFFFFu) != 0;
    }
    else if (is(T == double))
    {
        ulong bits = *cast(ulong*)&x;
        return (bits & 0x7FF0000000000000UL) == 0 &&
               (bits & 0x000FFFFFFFFFFFFFUL) != 0;
    }
    else if (is(T == real))
    {
        // TODO
        return false;
    }
}

/// 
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
