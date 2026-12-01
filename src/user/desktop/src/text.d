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
module user.desktop.src.text;

import ulib.gfx;

enum int textCellWidth = 7;
enum int textLineHeight = 14;

private enum int glyphWidth = 8;
private enum int glyphHeight = 14;
private enum int atlasColumns = 16;
private enum int atlasRows = 8;

struct TextFont
{
    private Canvas atlas;
}

bool textFontInit(TextFont* font, ImageBGRA* image) @nogc nothrow
{
    if (font is null)
        return false;

    font.atlas = Canvas.init;
    if (image is null ||
        image.width < atlasColumns * glyphWidth ||
        image.height < atlasRows * glyphHeight)
        return false;

    imageAsCanvas(image, &font.atlas);
    if (!font.atlas.valid())
    {
        font.atlas = Canvas.init;
        return false;
    }

    return true;
}

private uint blend(uint foreground, uint background, uint alpha) @nogc nothrow pure
{
    immutable uint inverseAlpha = 255 - alpha;
    uint result = 0;
    foreach (shift; [16, 8, 0])
    {
        immutable uint fg = (foreground >> shift) & 0xFF;
        immutable uint bg = (background >> shift) & 0xFF;
        result |= (((fg * alpha + bg * inverseAlpha + 127) / 255) & 0xFF) << shift;
    }
    return result;
}

private void drawGlyph(TextFont* font, Canvas* canvas, ubyte code, int x, int y, uint color)
    @nogc nothrow
{
    immutable int glyphX = (code % atlasColumns) * glyphWidth;
    immutable int glyphY = (code / atlasColumns) * glyphHeight;

    for (int py = 0; py < glyphHeight; py++)
    for (int px = 0; px < glyphWidth; px++)
    {
        immutable uint alpha = font.atlas.getPixel(glyphX + px, glyphY + py) >>> 24;
        if (alpha == 0)
            continue;
        if (alpha == 255)
        {
            canvas.setPixel(x + px, y + py, color);
            continue;
        }

        immutable uint background = canvas.getPixel(x + px, y + py);
        canvas.setPixel(x + px, y + py, blend(color, background, alpha));
    }
}

void textDraw(TextFont* font, Canvas* canvas, const(char)[] value, int x, int y, uint color)
    @nogc nothrow
{
    if (font is null || !font.atlas.valid() || canvas is null || !canvas.valid())
        return;

    immutable int startX = x;
    foreach (char c; value)
    {
        if (c == '\n')
        {
            x = startX;
            y += textLineHeight;
            continue;
        }
        if (c == '\r')
            continue;

        if (c != ' ')
        {
            ubyte code = cast(ubyte)c;
            if (code >= atlasColumns * atlasRows)
                code = '?';
            drawGlyph(font, canvas, code, x, y, color);
        }
        x += textCellWidth;
    }
}
