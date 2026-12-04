/*
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, and
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the
software to the public domain. We make this dedication for the benefit
of the public at large and to the detriment of our heirs and successors.
We intend this to be an overt act of relinquishment in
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
module ulib.gfx.textcell;

/*
 * Fixed-cell text rendering.
 */

import ulib.sys.dios;
import ulib.gfx.canvas;
import ulib.gfx.truetype;
import ulib.gfx.text: TextFont, blendSubpixel, floorDiv3;

/*
 * A `TextCellFont` rasterizes printable ASCII once and lazily caches other codepoints, with the
 * same filtering as `textDraw`. All characters share one cell size, so a character is placed by
 * its cell and not by the advance of the previous ones.
 *
 * With a monospace font every glyph fills its cell exactly. With a proportional font the cell
 * is as wide as the digit '0' and the glyphs are centered in their cells (wide ones such as 'W'
 * stick out into the neighbouring cells a little).
 */

enum int textCellFirst = 32;   // first character that has a glyph
enum int textCellCount = 95;   // 32..126
enum uint textCellUnicodeCacheCount = 256;

struct TextCellGlyph
{
    ubyte* coverage; // pixelW * 3 * height values: R, G, B coverage of each pixel; null for a blank glyph
    int pixelX;      // x of the first pixel of the glyph, from the left edge of its cell (may be negative)
    int pixelY;      // y of the first row of the glyph, from the top edge of its cell
    int pixelW;      // width in pixels
    int height;      // height in rows
}

struct TextCellCachedGlyph
{
    int codepoint;
    TextCellGlyph glyph;
}

struct TextCellFont
{
    TextCellGlyph[textCellCount] glyphs;
    TextCellCachedGlyph[textCellUnicodeCacheCount] unicodeGlyphs;
    TextFont font;
    int cellWidth;   // distance between two characters in a row
    int cellHeight;  // distance between two rows
    int baseline;
    float scale;
    uint nextUnicodeGlyph;
}

private bool textCellGlyphBuild(
    TextCellGlyph* g, TextFont* font, int codepoint,
    int cellWidth, int baseline, float scale) @nogc nothrow
{
    g.coverage = null;
    g.pixelX = 0;
    g.pixelY = 0;
    g.pixelW = 0;
    g.height = 0;

    int x0, y0, x1, y1;
    stbtt_GetCodepointBitmapBoxSubpixel(
        &font.face, codepoint, scale * 3.0f, scale, 0.0f, 0.0f,
        &x0, &y0, &x1, &y1);

    int glyphWidth = x1 - x0;
    int glyphHeight = y1 - y0;
    if (glyphWidth <= 0 || glyphHeight <= 0)
        return true;

    if (cast(size_t)glyphWidth > size_t.max / cast(size_t)glyphHeight)
        return false;

    auto glyphBitmap = cast(ubyte*)ucalloc(
        cast(size_t)glyphWidth, cast(size_t)glyphHeight);
    if (glyphBitmap is null)
        return false;

    stbtt_MakeCodepointBitmapSubpixel(
        &font.face, glyphBitmap, glyphWidth, glyphHeight, glyphWidth,
        scale * 3.0f, scale, 0.0f, 0.0f, codepoint);

    int advance;
    stbtt_GetCodepointHMetrics(&font.face, codepoint, &advance, null);
    int penX = (cellWidth - cast(int)(advance * scale + 0.5f)) / 2;

    immutable int[5] filter = [0x08, 0x4D, 0x56, 0x4D, 0x08];
    int sampleCount = glyphWidth + 6;
    int start = penX * 3 + x0 - 3;
    int firstPixel = floorDiv3(start);
    int lead = start - firstPixel * 3;
    int pixelWidth = (lead + sampleCount + 2) / 3;

    auto coverage = cast(ubyte*)ucalloc(
        cast(size_t)pixelWidth * 3, cast(size_t)glyphHeight);
    if (coverage is null)
    {
        ufree(glyphBitmap);
        return false;
    }

    for (int gy = 0; gy < glyphHeight; ++gy)
    {
        for (int sample = 0; sample < sampleCount; ++sample)
        {
            uint filtered = 0;
            int source = sample - 3;
            for (int tap = 0; tap < 5; ++tap)
            {
                int sourceX = source + tap - 2;
                if (sourceX >= 0 && sourceX < glyphWidth)
                    filtered += glyphBitmap[gy * glyphWidth + sourceX] *
                        filter[tap];
            }
            uint value = (filtered + 128) / 256;
            if (value > 255)
                value = 255;
            coverage[cast(size_t)gy * pixelWidth * 3 + lead + sample] =
                cast(ubyte)value;
        }
    }
    ufree(glyphBitmap);

    g.coverage = coverage;
    g.pixelX = firstPixel;
    g.pixelY = baseline + y0;
    g.pixelW = pixelWidth;
    g.height = glyphHeight;
    return true;
}

/// Frees the glyphs and font data.
void textCellFontDispose(TextCellFont* cf) @nogc nothrow
{
    if (cf is null)
        return;
    foreach (ref g; cf.glyphs)
    {
        if (g.coverage !is null)
            ufree(g.coverage);
        g.coverage = null;
        g.pixelX = 0;
        g.pixelY = 0;
        g.pixelW = 0;
        g.height = 0;
    }
    foreach (ref entry; cf.unicodeGlyphs)
    {
        if (entry.glyph.coverage !is null)
            ufree(entry.glyph.coverage);
        entry.codepoint = 0;
        entry.glyph.coverage = null;
        entry.glyph.pixelX = 0;
        entry.glyph.pixelY = 0;
        entry.glyph.pixelW = 0;
        entry.glyph.height = 0;
    }
    if (cf.font.data !is null)
    {
        stbtt_FreeFont(&cf.font.face);
        ufree(cf.font.data);
    }
    cf.font.data = null;
    cf.font.dataSize = 0;
    cf.font.face = stbtt_fontinfo.init;
    cf.cellWidth = 0;
    cf.cellHeight = 0;
    cf.baseline = 0;
    cf.scale = 0.0f;
    cf.nextUnicodeGlyph = 0;
}

/**
 * Renders the glyphs of `font` at the given height (the same measure as textPixelHeight:
 * ascent to descent, in pixels). `font` is not needed afterwards. False if it does not work
 * (then nothing is left allocated).
 */
bool textCellFontBuild(TextCellFont* cf, TextFont* font, int pixelHeight) @nogc nothrow
{
    if (cf is null || font is null || font.data is null || pixelHeight < 4)
        return false;

    // Start from an empty state without relying on a (large) struct initializer.
    foreach (ref g; cf.glyphs)
    {
        g.coverage = null;
        g.pixelX = 0;
        g.pixelY = 0;
        g.pixelW = 0;
        g.height = 0;
    }
    foreach (ref entry; cf.unicodeGlyphs)
    {
        entry.codepoint = 0;
        entry.glyph.coverage = null;
        entry.glyph.pixelX = 0;
        entry.glyph.pixelY = 0;
        entry.glyph.pixelW = 0;
        entry.glyph.height = 0;
    }
    cf.font.data = null;
    cf.font.dataSize = 0;
    cf.font.face = stbtt_fontinfo.init;
    cf.cellWidth = 0;
    cf.cellHeight = 0;
    cf.baseline = 0;
    cf.scale = 0.0f;
    cf.nextUnicodeGlyph = 0;

    if (font.dataSize == 0)
        return false;
    auto fontData = cast(ubyte*)umalloc(font.dataSize);
    if (fontData is null)
        return false;
    for (size_t i = 0; i < font.dataSize; ++i)
        fontData[i] = font.data[i];

    int fontOffset = stbtt_GetFontOffsetForIndex(fontData, 0);
    if (fontOffset < 0 ||
        stbtt_InitFont(&cf.font.face, fontData, fontOffset) == 0)
    {
        ufree(fontData);
        cf.font.face = stbtt_fontinfo.init;
        return false;
    }
    cf.font.data = fontData;
    cf.font.dataSize = font.dataSize;

    float scale = stbtt_ScaleForPixelHeight(&cf.font.face, pixelHeight);
    int ascent, descent, lineGap;
    stbtt_GetFontVMetrics(&cf.font.face, &ascent, &descent, &lineGap);

    int asc = cast(int)(ascent * scale + 0.5f);
    int desc = cast(int)(-descent * scale + 0.5f);
    int gap = cast(int)(lineGap * scale + 0.5f);
    if (desc < 0)
        desc = 0;
    if (gap < 0)
        gap = 0;
    int cellHeight = asc + desc + gap;
    int baseline = asc + gap / 2;

    int zeroAdvance;
    stbtt_GetCodepointHMetrics(&cf.font.face, '0', &zeroAdvance, null);
    int cellWidth = cast(int)(zeroAdvance * scale + 0.5f);
    if (cellWidth < 1 || cellHeight < 1)
    {
        textCellFontDispose(cf);
        return false;
    }

    for (int index = 0; index < textCellCount; ++index)
    {
        int codepoint = textCellFirst + index;
        TextCellGlyph* g = &cf.glyphs[index];
        if (!textCellGlyphBuild(g, &cf.font, codepoint,
                                cellWidth, baseline, scale))
        {
            textCellFontDispose(cf);
            return false;
        }
    }

    cf.cellWidth = cellWidth;
    cf.cellHeight = cellHeight;
    cf.baseline = baseline;
    cf.scale = scale;
    return true;
}

/**
 * Draws codepoint `codepoint` in the cell whose top left corner is x, y.
 */
void textCellFontDraw(
    TextCellFont* cf, Canvas* canvas, int codepoint,
    int x, int y, uint color) @nogc nothrow
{
    if (cf is null || cf.font.data is null ||
        canvas is null || !canvas.valid())
        return;
    if (codepoint < 0 || codepoint > 0x10FFFF ||
        (codepoint >= 0xD800 && codepoint <= 0xDFFF))
        codepoint = 0xFFFD;
    if (codepoint < textCellFirst ||
        (codepoint > 0x7E && codepoint < 0xA0))
        return;

    TextCellGlyph* g;
    if (codepoint < textCellFirst + textCellCount)
        g = &cf.glyphs[codepoint - textCellFirst];
    else
    {
        TextCellCachedGlyph* entry = null;
        foreach (ref cached; cf.unicodeGlyphs)
        {
            if (cached.codepoint == codepoint)
            {
                entry = &cached;
                break;
            }
        }

        if (entry is null)
        {
            entry = &cf.unicodeGlyphs[cf.nextUnicodeGlyph];
            cf.nextUnicodeGlyph = (cf.nextUnicodeGlyph + 1) %
                textCellUnicodeCacheCount;
            if (entry.glyph.coverage !is null)
                ufree(entry.glyph.coverage);
            entry.codepoint = codepoint;
            entry.glyph.coverage = null;
            entry.glyph.pixelX = 0;
            entry.glyph.pixelY = 0;
            entry.glyph.pixelW = 0;
            entry.glyph.height = 0;
            if (!textCellGlyphBuild(&entry.glyph, &cf.font, codepoint,
                                    cf.cellWidth, cf.baseline, cf.scale))
            {
                entry.codepoint = 0;
                return;
            }
        }
        g = &entry.glyph;
    }

    if (g.coverage is null)
        return;

    for (int gy = 0; gy < g.height; ++gy)
    {
        int targetY = y + g.pixelY + gy;
        if (targetY < 0 || targetY >= canvas.height)
            continue;

        uint* row = canvas.pixels + cast(size_t)targetY * cast(size_t)canvas.stride;
        const(ubyte)* src = g.coverage + cast(size_t)gy * cast(size_t)g.pixelW * 3;
        for (int px = 0; px < g.pixelW; ++px)
        {
            int targetX = x + g.pixelX + px;
            if (targetX < 0 || targetX >= canvas.width)
                continue;

            uint red = src[px * 3];
            uint green = src[px * 3 + 1];
            uint blue = src[px * 3 + 2];
            if ((red | green | blue) == 0)
                continue;

            uint pixel = row[targetX];
            pixel = blendSubpixel(color, pixel, red, 16);
            pixel = blendSubpixel(color, pixel, green, 8);
            pixel = blendSubpixel(color, pixel, blue, 0);
            row[targetX] = pixel;
        }
    }
}
