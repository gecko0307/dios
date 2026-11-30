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
 * Bit and byte-level manipulations
 *
 * Copyright: Timur Gafarov 2015-2026.
 * License: $(LINK2 https://boost.org/LICENSE_1_0.txt, Boost License 1.0).
 * Authors: Timur Gafarov
 */
module ulib.core.bitio;
 
/**
 * Endianness
 */
enum Endian
{
    Little,
    Big
}

/**
 * Returns high 4 bits of a byte
 */
pragma(inline, true)
T hiNibble(T)(T b) pure nothrow @nogc
{
    return ((b >> 4) & 0x0F);
}

///
unittest
{
    assert(hiNibble(0xFE) == 0x0F);
}

/**
 * Returns low 4 bits of a byte
 */
pragma(inline, true)
T loNibble(T)(T b) pure nothrow @nogc
{
    return (b & 0x0F);
}

///
unittest
{
    assert(loNibble(0xFE) == 0x0E);
}

/**
 * Sets bit at position pos in integer b to state
 */
pragma(inline, true)
T setBit(T)(T b, uint pos, bool state) pure nothrow @nogc
{
    if (state)
        return cast(T)(b | (1 << pos));
    else
        return cast(T)(b & ~(1 << pos));
}

///
unittest
{
    assert(setBit(0, 0, true) == 1);
    assert(setBit(1, 0, false) == 0);
}

/**
 * Returns bit at position pos in integer b
 */
pragma(inline, true)
bool getBit(T)(T b, uint pos) pure nothrow @nogc
{
    return ((b & (1 << pos)) != 0);
}

///
unittest
{
    assert(getBit(1, 0) == 1);
}


/**
 * Byte operations
 */
version(BigEndian)
{
    pragma(inline, true)
    ushort bigEndian(ushort value) pure nothrow @nogc
    {
        return value;
    }
    
    ///
    unittest
    {
        assert(bigEndian(cast(ushort)0x00FF) == 0x00FF);
    }

    pragma(inline, true)
    uint bigEndian(uint value) pure nothrow @nogc
    {
        return value;
    }

    ///
    unittest
    {
        assert(bigEndian(cast(uint)0x000000FF) == cast(uint)0x000000FF);
    }

    pragma(inline, true)
    ushort networkByteOrder(ushort value) pure nothrow @nogc
    {
        return value;
    }

    ///
    unittest
    {
        assert(networkByteOrder(cast(ushort)0x00FF) == 0x00FF);
    }

    pragma(inline, true)
    uint networkByteOrder(uint value) pure nothrow @nogc
    {
        return value;
    }

    ///
    unittest
    {
        assert(networkByteOrder(cast(uint)0x000000FF) == cast(uint)0x000000FF);
    }
    
    ///
    T littleEndianToNative(T)(const(ubyte)[] data) pure nothrow @nogc
    {
        static assert(T.sizeof == data.length);

        T result;

        static foreach (i; 0..T.sizeof)
            result |= cast(T)data[i] << ((T.sizeof - 1 - i) * 8);

        return result;
    }

    ///
    T bigEndianToNative(T)(const(ubyte)[] data) pure nothrow @nogc
    {
        static assert(T.sizeof == data.length);

        T result;

        static foreach (i; 0..T.sizeof)
            result |= cast(T)data[i] << (i * 8);

        return result;
    }
}

version(LittleEndian)
{
    pragma(inline, true)
    ushort bigEndian(ushort value) pure nothrow @nogc
    {
        return ((value & 0xFF) << 8) | ((value >> 8) & 0xFF);
    }

    ///
    unittest
    {
        assert(bigEndian(cast(ushort)0x00FF) == 0xFF00);
    }

    pragma(inline, true)
    uint bigEndian(uint value) pure nothrow @nogc
    {
        return value << 24
            | (value & 0x0000FF00) << 8
            | (value & 0x00FF0000) >> 8
            |  value >> 24;
    }

    ///
    unittest
    {
        assert(bigEndian(cast(uint)0x000000FF) == cast(uint)0xFF000000);
    }

    pragma(inline, true)
    ushort networkByteOrder(ushort value) pure nothrow @nogc
    {
        return bigEndian(value);
    }

    ///
    unittest
    {
        assert(networkByteOrder(cast(ushort)0x00FF) == 0xFF00);
    }

    pragma(inline, true)
    uint networkByteOrder(uint value) pure nothrow @nogc
    {
        return bigEndian(value);
    }

    ///
    unittest
    {
        assert(networkByteOrder(cast(uint)0x000000FF) == cast(uint)0xFF000000);
    }
    
    ///
    T littleEndianToNative(T)(const(ubyte)[] data) pure nothrow @nogc
    {
        static assert(T.sizeof == data.length);

        T result;

        static foreach (i; 0..T.sizeof)
            result |= cast(T)data[i] << (i * 8);

        return result;
    }

    ///
    T bigEndianToNative(T)(const(ubyte)[] data) pure nothrow @nogc
    {
        static assert(T.sizeof == data.length);

        T result;

        static foreach (i; 0..T.sizeof)
            result |= cast(T)data[i] << ((T.sizeof - 1 - i) * 8);

        return result;
    }
}

/**
 * Returns 16-bit integer n with swapped endianness
 */
pragma(inline, true)
T swapEndian16(T)(T n) pure nothrow @nogc
{
    return cast(T)((n >> 8) | (n << 8));
}

///
unittest
{
    assert(swapEndian16(cast(ushort)0xFF00) == 0x00FF);
}

/**
 * Constructs uint from an array of bytes
 */
pragma(inline, true)
uint bytesToUint(ubyte[4] src) pure nothrow @nogc
{
    return (src[0] << 24 | src[1] << 16 | src[2] << 8 | src[3]);
}

///
unittest
{
    assert(bytesToUint([0xee, 0x10, 0xab, 0xff]) == 0xee10abff);
}
