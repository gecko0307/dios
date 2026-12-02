/*
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the software
to the public domain. We make this dedication for the benefit of the
public at large and to the detriment of our heirs and successors.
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
module demos.truetype_window.src.main;

import ulib.dios;
import ulib.gfx;

int floorPixel(float position) @nogc nothrow
{
    int result = cast(int)position;
    if (cast(float)result > position)
        --result;
    return result;
}

int floorDiv3(int value) @nogc nothrow
{
    int result = value / 3;
    if (value % 3 < 0)
        --result;
    return result;
}

int mod3(int value) @nogc nothrow
{
    int result = value % 3;
    return result < 0 ? result + 3 : result;
}

uint blendCoverage(uint foreground, uint background, uint alpha)
{
    uint inverse = 255 - alpha;
    uint red = (((foreground >> 16) & 0xFF) * alpha +
                ((background >> 16) & 0xFF) * inverse + 127) / 255;
    uint green = (((foreground >> 8) & 0xFF) * alpha +
                  ((background >> 8) & 0xFF) * inverse + 127) / 255;
    uint blue = ((foreground & 0xFF) * alpha +
                 (background & 0xFF) * inverse + 127) / 255;
    return rgb(red, green, blue);
}

uint blendSubpixel(uint foreground, uint background,
                   uint coverage, int channelShift) @nogc nothrow
{
    uint mask = 0xFF << channelShift;
    uint source = (foreground >> channelShift) & 0xFF;
    uint destination = (background >> channelShift) & 0xFF;
    uint inverse = 255 - coverage;
    uint channel = (source * coverage + destination * inverse + 127) / 255;
    return (background & ~mask) | (channel << channelShift);
}

bool drawText(stbtt_fontinfo* font, Canvas* canvas,
                      const(char)[] text, int x, int baseline,
                      int pixelHeight, uint color)
{
    float scale = stbtt_ScaleForPixelHeight(font, pixelHeight);
    int penX = x;
    int previousCodepoint = 0;

    foreach (char character; text)
    {
        int codepoint = character;
        if (previousCodepoint != 0)
            penX += cast(int)(stbtt_GetCodepointKernAdvance(
                font, previousCodepoint, codepoint) * scale);

        int x0, y0, x1, y1;
        stbtt_GetCodepointBitmapBox(
            font, codepoint, scale, scale, &x0, &y0, &x1, &y1);

        int glyphWidth = x1 - x0;
        int glyphHeight = y1 - y0;
        if (glyphWidth > 0 && glyphHeight > 0)
        {
            auto glyphBitmap = cast(ubyte*)ucalloc(
                cast(size_t)glyphWidth, cast(size_t)glyphHeight);
            if (glyphBitmap is null)
                return false;

            int glyph = stbtt_FindGlyphIndex(font, codepoint);
            stbtt_MakeGlyphBitmap(
                font, glyphBitmap, glyphWidth, glyphHeight, glyphWidth,
                scale, scale, glyph);

            for (int gy = 0; gy < glyphHeight; ++gy)
            {
                for (int gx = 0; gx < glyphWidth; ++gx)
                {
                    int targetX = penX + x0 + gx;
                    int targetY = baseline + y0 + gy;
                    if (targetX < 0 || targetY < 0 ||
                        targetX >= canvas.width || targetY >= canvas.height)
                        continue;

                    uint coverage = glyphBitmap[gy * glyphWidth + gx];
                    if (coverage == 0)
                        continue;

                    uint background = canvas.getPixel(targetX, targetY);
                    canvas.setPixel(targetX, targetY,
                        blendCoverage(color, background, coverage));
                }
            }

            ufree(glyphBitmap);
        }

        int advanceWidth;
        stbtt_GetCodepointHMetrics(font, codepoint, &advanceWidth, null);
        penX += cast(int)(advanceWidth * scale);
        previousCodepoint = codepoint;
    }

    return true;
}

bool drawTextSubpixel(stbtt_fontinfo* font, Canvas* canvas,
                      const(char)[] text, int x, int baseline,
                      int pixelHeight, uint color)
{
    float scale = stbtt_ScaleForPixelHeight(font, pixelHeight);
    float penX = cast(float)x;
    int previousCodepoint = 0;
    immutable int[5] filter = [0x08, 0x4D, 0x56, 0x4D, 0x08]; // FreeType LCD filter

    foreach (char character; text)
    {
        int codepoint = character;
        if (previousCodepoint != 0)
            penX += stbtt_GetCodepointKernAdvance(
                font, previousCodepoint, codepoint) * scale;

        int penPixelX = floorPixel(penX);
        float shiftX = (penX - penPixelX) * 3.0f;
        int x0, y0, x1, y1;
        stbtt_GetCodepointBitmapBoxSubpixel(
            font, codepoint, scale * 3.0f, scale, shiftX, 0.0f,
            &x0, &y0, &x1, &y1);

        int glyphWidth = x1 - x0;
        int glyphHeight = y1 - y0;
        if (glyphWidth > 0 && glyphHeight > 0)
        {
            auto glyphBitmap = cast(ubyte*)ucalloc(
                cast(size_t)glyphWidth, cast(size_t)glyphHeight);
            if (glyphBitmap is null)
                return false;

            stbtt_MakeCodepointBitmapSubpixel(
                font, glyphBitmap, glyphWidth, glyphHeight, glyphWidth,
                scale * 3.0f, scale, shiftX, 0.0f, codepoint);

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

                    int subpixelX = penPixelX * 3 + x0 - 3 + sample;
                    int targetX = floorDiv3(subpixelX);
                    if (targetX < 0 || targetX >= canvas.width)
                        continue;

                    int channelShift = 16 - mod3(subpixelX) * 8;
                    uint background = canvas.getPixel(targetX, targetY);
                    canvas.setPixel(targetX, targetY,
                        blendSubpixel(color, background, coverage, channelShift));
                }
            }

            ufree(glyphBitmap);
        }

        int advanceWidth;
        stbtt_GetCodepointHMetrics(font, codepoint, &advanceWidth, null);
        penX += advanceWidth * scale;
        previousCodepoint = codepoint;
    }

    return true;
}

int main(string[] args)
{
    if (args.length == 0)
    {
        uputs("Usage: truetype <font.ttf>\n");
        return 1;
    }

    UStat stat;
    if (ustat(args[0].ptr, &stat) != 0 || stat.isDir != 0 ||
        stat.size < 12 || stat.size > int.max)
    {
        uprintf("Error: cannot read a TrueType font from \"%s\"\n", args[0].ptr);
        return 1;
    }

    int file = uopen(args[0].ptr, O_RDONLY);
    if (file < 0)
    {
        uprintf("Error: cannot open \"%s\"\n", args[0].ptr);
        return 1;
    }
    scope(exit) uclose(file);

    size_t fontSize = cast(size_t)stat.size;
    auto fontData = cast(ubyte*)umalloc(fontSize);
    if (fontData is null)
    {
        uputs("Error: not enough memory to load the font\n");
        return 1;
    }
    scope(exit) ufree(fontData);

    if (ureadfull(file, fontData, fontSize) != cast(long)fontSize)
    {
        uprintf("Error: failed to read \"%s\"\n", args[0].ptr);
        return 1;
    }

    stbtt_fontinfo font;
    int fontOffset = stbtt_GetFontOffsetForIndex(fontData, 0);
    if (fontOffset < 0 || stbtt_InitFont(&font, fontData, fontOffset) == 0)
    {
        uprintf("Error: \"%s\" is not a supported TrueType font\n", args[0].ptr);
        return 1;
    }

    Window window;
    if (!windowCreate(&window, 640, 180))
    {
        uputs("Error: could not create a window\n");
        return 1;
    }
    scope(exit) windowClose(&window);

    windowSetTitle(&window, "TrueType Text Demo");
    if (!window.serverRunning)
        uputs("Warning: no graphics server running\n");
    else
    {
        GfxInfo gfxInfo;
        ugfxInfo(&gfxInfo);
        windowSetPosition(&window,
            cast(int)gfxInfo.width / 2 - window.canvas.width / 2,
            cast(int)gfxInfo.height / 2 - window.canvas.height / 2);
    }

    //window.canvas.clear(rgb(20, 28, 44));
    window.canvas.clear(rgb(230, 230, 230));
    window.canvas.fillRect(0, 0, window.canvas.width, 5, rgb(70, 180, 230));

    auto text1Color = rgb(0, 0, 0); //rgb(240, 245, 255);
    auto text2Color = rgb(0, 0, 0); //rgb(150, 195, 220);

    if (!drawTextSubpixel(&font, &window.canvas, "Hello, TrueType!", 28, 84, 48, text1Color) ||
        !drawTextSubpixel(&font, &window.canvas, "Font rasterized with stb_truetype and subpixel rendering", 30, 137, 16, text2Color))
    {
        uputs("Error: not enough memory to rasterize a glyph\n");
        return 1;
    }

    bool running = true;
    bool redraw = true;
    while (running)
    {
        GfxEvent event;
        bool got = windowPoll(&window, &event, 16);
        while (got)
        {
            if (event.type == GFX_EV_CLOSE)
                running = false;
            else if (event.type == GFX_EV_SERVER && event.a != 0)
                redraw = true;

            got = windowPoll(&window, &event, 0);
        }

        if (redraw)
        {
            windowCommit(&window);
            redraw = false;
        }
    }

    return 0;
}
