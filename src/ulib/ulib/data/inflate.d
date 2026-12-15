/*
 * tinflate - tiny inflate
 *
 * Copyright (c) 2003-2019 Joergen Ibsen
 *
 * This software is provided 'as-is', without any express or implied
 * warranty. In no event will the authors be held liable for any damages
 * arising from the use of this software.
 *
 * Permission is granted to anyone to use this software for any purpose,
 * including commercial applications, and to alter it and redistribute it
 * freely, subject to the following restrictions:
 *
 *   1. The origin of this software must not be misrepresented; you must
 *      not claim that you wrote the original software. If you use this
 *      software in a product, an acknowledgment in the product
 *      documentation would be appreciated but is not required.
 *
 *   2. Altered source versions must be plainly marked as such, and must
 *      not be misrepresented as being the original software.
 *
 *   3. This notice may not be removed or altered from any source
 *      distribution.
 */
module ulib.data.inflate;

/**
 * Status codes returned.
 */
alias tinf_error_code = int;
enum: tinf_error_code
{
    TINF_OK         = 0,  // Success
    TINF_DATA_ERROR = -3, // Input error
    TINF_BUF_ERROR  = -5  // Not enough room for output
}

private struct tinf_tree
{
    ushort[16] counts;   // Number of codes with a given length
    ushort[288] symbols; // Symbols sorted by code
    int max_sym;
}

private struct tinf_data
{
    const(ubyte)* source;
    const(ubyte)* source_end;
    uint tag;
    int bitcount;
    int overflow;

    ubyte* dest_start;
    ubyte* dest;
    ubyte* dest_end;

    tinf_tree ltree; // Literal/length tree
    tinf_tree dtree; // Distance tree
}

// Utility functions

private uint read_le16(const(ubyte)* p) nothrow @nogc
{
    return (cast(uint)p[0])
         | (cast(uint)p[1] << 8);
}

// Build fixed Huffman trees
private void tinf_build_fixed_trees(tinf_tree* lt, tinf_tree* dt) nothrow @nogc
{
    int i;

    // Build fixed literal/length tree
    for (i = 0; i < 16; ++i)
        lt.counts[i] = 0;

    lt.counts[7] = 24;
    lt.counts[8] = 152;
    lt.counts[9] = 112;

    for (i = 0; i < 24; ++i)
        lt.symbols[i] = cast(ushort)(256 + i);
    for (i = 0; i < 144; ++i)
        lt.symbols[24 + i] = cast(ushort)i;
    for (i = 0; i < 8; ++i)
        lt.symbols[24 + 144 + i] = cast(ushort)(280 + i);
    for (i = 0; i < 112; ++i)
        lt.symbols[24 + 144 + 8 + i] = cast(ushort)(144 + i);

    lt.max_sym = 285;

    // Build fixed distance tree
    for (i = 0; i < 16; ++i)
        dt.counts[i] = 0;

    dt.counts[5] = 32;

    for (i = 0; i < 32; ++i)
        dt.symbols[i] = cast(ushort)i;

    dt.max_sym = 29;
}

// Given an array of code lengths, build a tree
private int tinf_build_tree(tinf_tree* t, const(ubyte)* lengths, uint num) nothrow @nogc
{
    ushort[16] offs;
    uint i, num_codes, available;

    assert(num <= 288);

    for (i = 0; i < 16; ++i)
        t.counts[i] = 0;

    t.max_sym = -1;

    // Count number of codes for each non-zero length
    for (i = 0; i < num; ++i)
    {
        assert(lengths[i] <= 15);

        if (lengths[i])
        {
            t.max_sym = i;
            t.counts[lengths[i]]++;
        }
    }

    // Compute offset table for distribution sort
    for (available = 1, num_codes = 0, i = 0; i < 16; ++i)
    {
        uint used = t.counts[i];

        // Check length contains no more codes than available
        if (used > available)
            return TINF_DATA_ERROR;
        available = 2 * (available - used);

        offs[i] = cast(ushort)num_codes;
        num_codes += used;
    }

    /*
     * Check all codes were used, or for the special case of only one
     * code that it has length 1
     */
    if ((num_codes > 1 && available > 0)
     || (num_codes == 1 && t.counts[1] != 1))
        return TINF_DATA_ERROR;

    // Fill in symbols sorted by code
    for (i = 0; i < num; ++i)
    {
        if (lengths[i])
            t.symbols[offs[lengths[i]]++] = cast(ushort)i;
    }

    /*
     * For the special case of only one code (which will be 0) add a
     * code 1 which results in a symbol that is too large
     */
    if (num_codes == 1)
    {
        t.counts[1] = 2;
        t.symbols[1] = cast(ushort)(t.max_sym + 1);
    }

    return TINF_OK;
}

// Decode functions

private void tinf_refill(tinf_data* d, int num) nothrow @nogc
{
    assert(num >= 0 && num <= 32);

    // Read bytes until at least num bits available
    while (d.bitcount < num)
    {
        if (d.source != d.source_end)
            d.tag |= cast(uint)*d.source++ << d.bitcount;
        else
            d.overflow = 1;
        d.bitcount += 8;
    }

    assert(d.bitcount <= 32);
}

private uint tinf_getbits_no_refill(tinf_data* d, int num) nothrow @nogc
{
    uint bits;

    assert(num >= 0 && num <= d.bitcount);

    // Get bits from tag
    bits = d.tag & ((1UL << num) - 1);

    // Remove bits from tag
    d.tag >>= num;
    d.bitcount -= num;

    return bits;
}

// Get num bits from source stream
private uint tinf_getbits(tinf_data* d, int num) nothrow @nogc
{
    tinf_refill(d, num);
    return tinf_getbits_no_refill(d, num);
}

// Read a num bit value from stream and add base
private uint tinf_getbits_base(tinf_data* d, int num, int base) nothrow @nogc
{
    return base + (num ? tinf_getbits(d, num) : 0);
}

// Given a data stream and a tree, decode a symbol
private int tinf_decode_symbol(tinf_data* d, const(tinf_tree)* t) nothrow @nogc
{
    int base = 0, offs = 0;
    int len;

    /*
     * Get more bits while code index is above number of codes
     *
     * Rather than the actual code, we are computing the position of the
     * code in the sorted order of codes, which is the index of the
     * corresponding symbol.
     *
     * Conceptually, for each code length (level in the tree), there are
     * counts[len] leaves on the left and internal nodes on the right.
     * The index we have decoded so far is base + offs, and if that
     * falls within the leaves we are done. Otherwise we adjust the range
     * of offs and add one more bit to it.
     */
    for (len = 1; ; ++len)
    {
        offs = 2 * offs + tinf_getbits(d, 1);

        assert(len <= 15);

        if (offs < t.counts[len])
            break;

        base += t.counts[len];
        offs -= t.counts[len];
    }

    assert(base + offs >= 0 && base + offs < 288);

    return t.symbols[base + offs];
}

// Given a data stream, decode dynamic trees from it
private int tinf_decode_trees(tinf_data* d, tinf_tree* lt, tinf_tree* dt) nothrow @nogc
{
    ubyte[288 + 32] lengths;

    // Special ordering of code length codes
    static immutable(ubyte)[19] clcidx = [
        16, 17, 18, 0,  8, 7,  9, 6, 10, 5,
        11,  4, 12, 3, 13, 2, 14, 1, 15
    ];

    uint hlit, hdist, hclen;
    uint i, num, length;
    int res;

    // Get 5 bits HLIT (257-286)
    hlit = tinf_getbits_base(d, 5, 257);

    // Get 5 bits HDIST (1-32)
    hdist = tinf_getbits_base(d, 5, 1);

    // Get 4 bits HCLEN (4-19)
    hclen = tinf_getbits_base(d, 4, 4);

    /*
     * The RFC limits the range of HLIT to 286, but lists HDIST as range
     * 1-32, even though distance codes 30 and 31 have no meaning. While
     * we could allow the full range of HLIT and HDIST to make it possible
     * to decode the fixed trees with this function, we consider it an
     * error here.
     *
     * See also: https://github.com/madler/zlib/issues/82
     */
    if (hlit > 286 || hdist > 30)
        return TINF_DATA_ERROR;

    for (i = 0; i < 19; ++i)
        lengths[i] = 0;

    // Read code lengths for code length alphabet
    for (i = 0; i < hclen; ++i)
    {
        // Get 3 bits code length (0-7)
        uint clen = tinf_getbits(d, 3);

        lengths[clcidx[i]] = cast(ubyte)clen;
    }

    // Build code length tree (in literal/length tree to save space)
    res = tinf_build_tree(lt, lengths.ptr, 19);

    if (res != TINF_OK)
        return res;

    // Check code length tree is not empty
    if (lt.max_sym == -1)
        return TINF_DATA_ERROR;

    // Decode code lengths for the dynamic trees
    for (num = 0; num < hlit + hdist; )
    {
        int sym = tinf_decode_symbol(d, lt);

        if (sym > lt.max_sym)
            return TINF_DATA_ERROR;

        switch (sym)
        {
            case 16:
                // Copy previous code length 3-6 times (read 2 bits)
                if (num == 0)
                    return TINF_DATA_ERROR;
                sym = lengths[num - 1];
                length = tinf_getbits_base(d, 2, 3);
                break;
            case 17:
                // Repeat code length 0 for 3-10 times (read 3 bits)
                sym = 0;
                length = tinf_getbits_base(d, 3, 3);
                break;
            case 18:
                // Repeat code length 0 for 11-138 times (read 7 bits)
                sym = 0;
                length = tinf_getbits_base(d, 7, 11);
                break;
            default:
                // Values 0-15 represent the actual code lengths
                length = 1;
                break;
        }

        if (length > hlit + hdist - num)
            return TINF_DATA_ERROR;

        while (length--)
            lengths[num++] = cast(ubyte)sym;
    }

    // Check EOB symbol is present
    if (lengths[256] == 0)
        return TINF_DATA_ERROR;

    // Build dynamic trees
    res = tinf_build_tree(lt, lengths.ptr, hlit);

    if (res != TINF_OK)
        return res;

    res = tinf_build_tree(dt, lengths.ptr + hlit, hdist);

    if (res != TINF_OK)
        return res;

    return TINF_OK;
}

// Block inflate functions

// Given a stream and two trees, inflate a block of data
private int tinf_inflate_block_data(tinf_data* d, tinf_tree* lt, tinf_tree* dt) nothrow @nogc
{
    // Extra bits and base tables for length codes
    static immutable(ubyte)[30] length_bits = [
        0, 0, 0, 0, 0, 0, 0, 0, 1, 1,
        1, 1, 2, 2, 2, 2, 3, 3, 3, 3,
        4, 4, 4, 4, 5, 5, 5, 5, 0, 127
    ];

    static immutable(ushort)[30] length_base = [
         3,  4,  5,   6,   7,   8,   9,  10,  11,  13,
        15, 17, 19,  23,  27,  31,  35,  43,  51,  59,
        67, 83, 99, 115, 131, 163, 195, 227, 258,   0
    ];

    // Extra bits and base tables for distance codes
    static immutable(ubyte)[30] dist_bits = [
        0, 0,  0,  0,  1,  1,  2,  2,  3,  3,
        4, 4,  5,  5,  6,  6,  7,  7,  8,  8,
        9, 9, 10, 10, 11, 11, 12, 12, 13, 13
    ];

    static immutable(ushort)[30] dist_base = [
           1,    2,    3,    4,    5,    7,    9,    13,    17,    25,
          33,   49,   65,   97,  129,  193,  257,   385,   513,   769,
        1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577
    ];

    for (;;)
    {
        int sym = tinf_decode_symbol(d, lt);

        // Check for overflow in bit reader
        if (d.overflow)
            return TINF_DATA_ERROR;

        if (sym < 256)
        {
            if (d.dest == d.dest_end)
                return TINF_BUF_ERROR;
            *d.dest++ = cast(ubyte)sym;
        }
        else
        {
            int length, dist, offs;
            int i;

            // Check for end of block
            if (sym == 256)
                return TINF_OK;

            // Check sym is within range and distance tree is not empty
            if (sym > lt.max_sym || sym - 257 > 28 || dt.max_sym == -1)
                return TINF_DATA_ERROR;

            sym -= 257;

            // Possibly get more bits from length code
            length = tinf_getbits_base(d, length_bits[sym], length_base[sym]);

            dist = tinf_decode_symbol(d, dt);

            // Check dist is within range
            if (dist > dt.max_sym || dist > 29)
                return TINF_DATA_ERROR;

            // Possibly get more bits from distance code
            offs = tinf_getbits_base(d, dist_bits[dist], dist_base[dist]);

            if (offs > d.dest - d.dest_start)
                return TINF_DATA_ERROR;

            if (d.dest_end - d.dest < length)
                return TINF_BUF_ERROR;

            // Copy match
            for (i = 0; i < length; ++i)
                d.dest[i] = d.dest[i - offs];

            d.dest += length;
        }
    }
}

// Inflate an uncompressed block of data
private int tinf_inflate_uncompressed_block(tinf_data* d) nothrow @nogc
{
    uint length, invlength;

    if (d.source_end - d.source < 4)
        return TINF_DATA_ERROR;

    // Get length
    length = read_le16(d.source);

    // Get one's complement of length
    invlength = read_le16(d.source + 2);

    // Check length
    if (length != (~invlength & 0x0000FFFF))
        return TINF_DATA_ERROR;

    d.source += 4;

    if (d.source_end - d.source < length)
        return TINF_DATA_ERROR;

    if (d.dest_end - d.dest < length)
        return TINF_BUF_ERROR;

    // Copy block
    while (length--)
        *d.dest++ = *d.source++;

    // Make sure we start next block on a byte boundary
    d.tag = 0;
    d.bitcount = 0;

    return TINF_OK;
}

// Inflate a block of data compressed with fixed Huffman trees
private int tinf_inflate_fixed_block(tinf_data* d) nothrow @nogc
{
    // Build fixed Huffman trees
    tinf_build_fixed_trees(&d.ltree, &d.dtree);

    // Decode block using fixed trees
    return tinf_inflate_block_data(d, &d.ltree, &d.dtree);
}

// Inflate a block of data compressed with dynamic Huffman trees
private int tinf_inflate_dynamic_block(tinf_data* d) nothrow @nogc
{
    // Decode trees from stream
    int res = tinf_decode_trees(d, &d.ltree, &d.dtree);

    if (res != TINF_OK)
        return res;

    // Decode block using decoded trees
    return tinf_inflate_block_data(d, &d.ltree, &d.dtree);
}

// Public functions

extern(C):

/*
// Initialize global (static) data
void tinf_init() nothrow @nogc
{
    return;
}
*/

// Inflate stream from source to dest
int tinf_uncompress(void* dest, uint* destLen, const(void)* source, uint sourceLen) nothrow @nogc
{
    tinf_data d;
    int bfinal;

    // Initialize data
    d.source = cast(const(ubyte)*)source;
    d.source_end = d.source + sourceLen;
    d.tag = 0;
    d.bitcount = 0;
    d.overflow = 0;

    d.dest = cast(ubyte*)dest;
    d.dest_start = d.dest;
    d.dest_end = d.dest + *destLen;

    do
    {
        uint btype;
        int res;

        // Read final block flag
        bfinal = tinf_getbits(&d, 1);

        // Read block type (2 bits)
        btype = tinf_getbits(&d, 2);

        // Decompress block
        switch (btype)
        {
            case 0:
                // Decompress uncompressed block
                res = tinf_inflate_uncompressed_block(&d);
                break;
            case 1:
                // Decompress block with fixed Huffman trees
                res = tinf_inflate_fixed_block(&d);
                break;
            case 2:
                // Decompress block with dynamic Huffman trees
                res = tinf_inflate_dynamic_block(&d);
                break;
            default:
                res = TINF_DATA_ERROR;
                break;
        }

        if (res != TINF_OK)
            return res;
    }
    while (!bfinal);

    // Check for overflow in bit reader
    if (d.overflow)
        return TINF_DATA_ERROR;

    *destLen = cast(uint)(d.dest - d.dest_start);

    return TINF_OK;
}
