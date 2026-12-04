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
import ulib.text.utf8;

__gshared uint textPixelHeight = 16;
__gshared uint textLineHeight = 16;

struct TextFont
{
    package ubyte* data;
    package size_t dataSize;
    package stbtt_fontinfo face;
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
    font.dataSize = 0;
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
    font.dataSize = fontSize;
    return true;
}

void textFontDispose(TextFont* font) @nogc nothrow
{
    if (font is null)
        return;
    stbtt_FreeFont(&font.face);
    if (font.data !is null)
        ufree(font.data);
    font.data = null;
    font.dataSize = 0;
    font.face = stbtt_fontinfo.init;
}

package uint blendSubpixel(uint foreground, uint background,
                           uint coverage, int channelShift) @nogc nothrow
{
    uint mask = 0xFF << channelShift;
    uint source = (foreground >> channelShift) & 0xFF;
    uint destination = (background >> channelShift) & 0xFF;
    uint inverse = 255 - coverage;
    uint channel = (source * coverage + destination * inverse + 127) / 255;
    return (background & ~mask) | (channel << channelShift);
}

package int floorDiv3(int value) @nogc nothrow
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
    UTF8Decoder decoder;
    decoder.input = cast(string)value;
    while (true)
    {
        int codepoint = decoder.decodeNext();
        if (codepoint == UTF8_END)
            break;
        if (codepoint == UTF8_ERROR || codepoint > 0x10FFFF)
            codepoint = 0xFFFD;

        if (codepoint == '\n')
            break;
        if (codepoint == '\r')
            continue;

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
    UTF8Decoder decoder;
    decoder.input = cast(string)value;

    while (true)
    {
        int codepoint = decoder.decodeNext();
        if (codepoint == UTF8_END)
            break;
        if (codepoint == UTF8_ERROR || codepoint > 0x10FFFF)
            codepoint = 0xFFFD;

        if (codepoint == '\n')
        {
            penX = x;
            baseline += textLineHeight;
            previousCodepoint = 0;
            continue;
        }
        if (codepoint == '\r')
            continue;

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
