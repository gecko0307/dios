/*
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the software
to the public domain. We make this dedication for the benefit of
the public at large and to the detriment of our heirs and successors.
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
module ulib.gfx.text;

/*
 * Simple text label rendering module.
 */

import ulib.sys.dios;
import ulib.gfx.canvas;
import ulib.gfx.truetype;

__gshared uint textPixelHeight = 16;
__gshared uint textLineHeight = 16;

struct TextFont
{
    private ubyte* data;
    private stbtt_fontinfo face;
}

void textSetHeight(uint fontHeight, uint lineHeight)
{
    textPixelHeight = fontHeight;
    textLineHeight = lineHeight;
}

bool textFontLoad(TextFont* font, const(char)* path) @nogc nothrow
{
    if (font is null || path is null)
        return false;

    font.data = null;
    font.face = stbtt_fontinfo.init;

    UStat stat;
    if (ustat(path, &stat) != 0 || stat.isDir != 0 ||
        stat.size < 12 || stat.size > int.max)
        return false;

    int file = uopen(path, O_RDONLY);
    if (file < 0)
        return false;
    scope(exit) uclose(file);

    size_t fontSize = cast(size_t)stat.size;
    auto data = cast(ubyte*)umalloc(fontSize);
    if (data is null)
        return false;

    if (ureadfull(file, data, fontSize) != cast(long)fontSize)
    {
        ufree(data);
        return false;
    }

    int fontOffset = stbtt_GetFontOffsetForIndex(data, 0);
    if (fontOffset < 0 || stbtt_InitFont(&font.face, data, fontOffset) == 0)
    {
        font.face = stbtt_fontinfo.init;
        ufree(data);
        return false;
    }

    font.data = data;
    return true;
}

void textFontDispose(TextFont* font) @nogc nothrow
{
    if (font is null)
        return;
    if (font.data !is null)
        ufree(font.data);
    font.data = null;
    font.face = stbtt_fontinfo.init;
}

private uint blendSubpixel(uint foreground, uint background,
                           uint coverage, int channelShift) @nogc nothrow
{
    uint mask = 0xFF << channelShift;
    uint source = (foreground >> channelShift) & 0xFF;
    uint destination = (background >> channelShift) & 0xFF;
    uint inverse = 255 - coverage;
    uint channel = (source * coverage + destination * inverse + 127) / 255;
    return (background & ~mask) | (channel << channelShift);
}

private int floorDiv3(int value) @nogc nothrow
{
    int result = value / 3;
    if (value % 3 < 0)
        --result;
    return result;
}

private int mod3(int value) @nogc nothrow
{
    int result = value % 3;
    return result < 0 ? result + 3 : result;
}

int textMeasure(TextFont* font, const(char)[] value) @nogc nothrow
{
    if (font is null || font.data is null)
        return 0;

    float scale = stbtt_ScaleForPixelHeight(&font.face, textPixelHeight);
    int width = 0;
    int previousCodepoint = 0;
    foreach (char character; value)
    {
        if (character == '\n')
            break;
        if (character == '\r')
            continue;

        int codepoint = character;
        if (previousCodepoint != 0)
            width += cast(int)(stbtt_GetCodepointKernAdvance(
                &font.face, previousCodepoint, codepoint) * scale);

        int advanceWidth;
        stbtt_GetCodepointHMetrics(&font.face, codepoint, &advanceWidth, null);
        width += cast(int)(advanceWidth * scale);
        previousCodepoint = codepoint;
    }
    return width;
}

bool textDraw(TextFont* font, Canvas* canvas, const(char)[] value,
              int x, int y, uint color) @nogc nothrow
{
    if (font is null || font.data is null || canvas is null || !canvas.valid())
        return false;

    float scale = stbtt_ScaleForPixelHeight(&font.face, textPixelHeight);
    int ascent;
    stbtt_GetFontVMetrics(&font.face, &ascent, null, null);
    int baseline = y + cast(int)(ascent * scale);
    int penX = x;
    int previousCodepoint = 0;
    immutable int[5] filter = [0x08, 0x4D, 0x56, 0x4D, 0x08];

    foreach (char character; value)
    {
        if (character == '\n')
        {
            penX = x;
            baseline += textLineHeight;
            previousCodepoint = 0;
            continue;
        }
        if (character == '\r')
            continue;

        int codepoint = character;
        if (previousCodepoint != 0)
            penX += cast(int)(stbtt_GetCodepointKernAdvance(
                &font.face, previousCodepoint, codepoint) * scale);

        int x0, y0, x1, y1;
        stbtt_GetCodepointBitmapBoxSubpixel(
            &font.face, codepoint, scale * 3.0f, scale, 0.0f, 0.0f,
            &x0, &y0, &x1, &y1);

        int glyphWidth = x1 - x0;
        int glyphHeight = y1 - y0;
        if (glyphWidth > 0 && glyphHeight > 0)
        {
            if (cast(size_t)glyphWidth >
                size_t.max / cast(size_t)glyphHeight)
                return false;

            auto glyphBitmap = cast(ubyte*)ucalloc(
                cast(size_t)glyphWidth, cast(size_t)glyphHeight);
            if (glyphBitmap is null)
                return false;

            scope(exit) ufree(glyphBitmap);
            stbtt_MakeCodepointBitmapSubpixel(
                &font.face, glyphBitmap, glyphWidth, glyphHeight, glyphWidth,
                scale * 3.0f, scale, 0.0f, 0.0f, codepoint);

            for (int gy = 0; gy < glyphHeight; ++gy)
            {
                int targetY = baseline + y0 + gy;
                if (targetY < 0 || targetY >= canvas.height)
                    continue;

                for (int sample = 0; sample < glyphWidth + 6; ++sample)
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
                    uint coverage = (filtered + 128) / 256;
                    if (coverage == 0)
                        continue;

                    int subpixelX = penX * 3 + x0 - 3 + sample;
                    int targetX = floorDiv3(subpixelX);
                    if (targetX < 0 || targetX >= canvas.width)
                        continue;

                    int channelShift = 16 - mod3(subpixelX) * 8;
                    uint background = canvas.getPixel(targetX, targetY);
                    canvas.setPixel(targetX, targetY,
                        blendSubpixel(color, background, coverage, channelShift));
                }
            }
        }

        int advanceWidth;
        stbtt_GetCodepointHMetrics(&font.face, codepoint, &advanceWidth, null);
        penX += cast(int)(advanceWidth * scale);
        previousCodepoint = codepoint;
    }

    return true;
}

/*
 * Fixed-cell text.
 *
 * A `TextCellFont` rasterizes the printable ASCII characters (32..126) once, with the same
 * filtering as `textDraw`, and keeps the result: drawing a character is then only a blend.
 * All characters share one cell size, so a character is placed by its cell and not by the 
 * advance of the previous ones.
 *
 * With a monospace font every glyph fills its cell exactly. With a proportional font the cell
 * is as wide as the digit '0' and the glyphs are centered in their cells (wide ones such as 'W'
 * stick out into the neighbouring cells a little).
 */

enum int textCellFirst = 32;   // first character that has a glyph
enum int textCellCount = 95;   // 32..126

struct TextCellGlyph
{
    ubyte* coverage; // pixelW * 3 * height values: R, G, B coverage of each pixel; null for a blank glyph
    int pixelX;      // x of the first pixel of the glyph, from the left edge of its cell (may be negative)
    int pixelY;      // y of the first row of the glyph, from the top edge of its cell
    int pixelW;      // width in pixels
    int height;      // height in rows
}

struct TextCellFont
{
    TextCellGlyph[textCellCount] glyphs;
    int cellWidth;   // distance between two characters in a row
    int cellHeight;  // distance between two rows
}

/// Frees the glyphs.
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
    cf.cellWidth = 0;
    cf.cellHeight = 0;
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
    cf.cellWidth = 0;
    cf.cellHeight = 0;

    float scale = stbtt_ScaleForPixelHeight(&font.face, pixelHeight);
    int ascent, descent, lineGap;
    stbtt_GetFontVMetrics(&font.face, &ascent, &descent, &lineGap);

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
    stbtt_GetCodepointHMetrics(&font.face, '0', &zeroAdvance, null);
    int cellWidth = cast(int)(zeroAdvance * scale + 0.5f);
    if (cellWidth < 1 || cellHeight < 1)
        return false;

    immutable int[5] filter = [0x08, 0x4D, 0x56, 0x4D, 0x08];

    for (int index = 0; index < textCellCount; ++index)
    {
        int codepoint = textCellFirst + index;

        int x0, y0, x1, y1;
        stbtt_GetCodepointBitmapBoxSubpixel(
            &font.face, codepoint, scale * 3.0f, scale, 0.0f, 0.0f,
            &x0, &y0, &x1, &y1);

        int glyphWidth = x1 - x0;   // in subpixels
        int glyphHeight = y1 - y0;
        if (glyphWidth <= 0 || glyphHeight <= 0)
            continue;               // a space, for instance

        auto glyphBitmap = cast(ubyte*)ucalloc(
            cast(size_t)glyphWidth, cast(size_t)glyphHeight);
        if (glyphBitmap is null)
        {
            textCellFontDispose(cf);
            return false;
        }
        stbtt_MakeCodepointBitmapSubpixel(
            &font.face, glyphBitmap, glyphWidth, glyphHeight, glyphWidth,
            scale * 3.0f, scale, 0.0f, 0.0f, codepoint);

        // Where the glyph goes in its cell: centered in the cell by its advance.
        int advance;
        stbtt_GetCodepointHMetrics(&font.face, codepoint, &advance, null);
        int penX = (cellWidth - cast(int)(advance * scale + 0.5f)) / 2;

        // The filtered samples cover glyphWidth + 6 subpixels, starting at `start` (relative to
        // the cell). They are stored from the first whole pixel (`lead` unused subpixels first).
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
            textCellFontDispose(cf);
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
                coverage[cast(size_t)gy * pixelWidth * 3 + lead + sample] = cast(ubyte)value;
            }
        }
        ufree(glyphBitmap);

        TextCellGlyph* g = &cf.glyphs[index];
        g.coverage = coverage;
        g.pixelX = firstPixel;
        g.pixelY = baseline + y0;
        g.pixelW = pixelWidth;
        g.height = glyphHeight;
    }

    cf.cellWidth = cellWidth;
    cf.cellHeight = cellHeight;
    return true;
}

/**
 * Draws character `c` in the cell whose top left corner is x, y. Characters outside 32..126
 * and blanks draw nothing (the background is left as it is).
 */
void textCellFontDraw(
    const(TextCellFont)* cf, Canvas* canvas, char c,
    int x, int y, uint color) @nogc nothrow
{
    if (cf is null || canvas is null || !canvas.valid())
        return;
    if (c < textCellFirst || c >= textCellFirst + textCellCount)
        return;

    const(TextCellGlyph)* g = &cf.glyphs[c - textCellFirst];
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
