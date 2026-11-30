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
