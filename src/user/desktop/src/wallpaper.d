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
module wallpaper;

import ulib.gfx;
import config;

struct Wallpaper
{
    uint width;
    uint height;
    uint[] data;
}

private __gshared Wallpaper _wallpaper;

// Widest canvas the tables below can serve (the kernel's GFX_MAX_SIDE is 4096)
private enum uint MAX_COLUMNS = 4096;

// Per destination column: the two source columns and the weight of the second one.
// Computed once per draw instead of once per pixel.
private __gshared int[MAX_COLUMNS] _colX0;
private __gshared int[MAX_COLUMNS] _colX1;
private __gshared float[MAX_COLUMNS] _colFx;

void wallpaperInit(ImageBGRA* img)
{
    _wallpaper.width = img.width;
    _wallpaper.height = img.height;
    _wallpaper.data = (cast(uint*)img.data.ptr)[0..img.data.length / uint.sizeof];
}

// Source coordinate -> two neighbouring source texels and the weight of the second one.
// Clamped to the picture, so the last column / row repeat at the border.
pragma(inline, true)
private void sampleAxis(float src, int size, int* i0, int* i1, float* f)
{
    int a = cast(int)src;       // truncates toward zero, like the original code
    float frac = src - a;
    if (a < 0)
    {
        a = 0;
        frac = 0.0f;
    }
    int b = a + 1;
    if (b >= size)
    {
        b = size - 1;
        frac = 0.0f;
    }
    *i0 = a;
    *i1 = b;
    *f = frac;
}

void wallpaperDraw(Canvas* canvas, WallpaperMode mode = wallpaperMode)
{
    wallpaperDrawRegion(canvas, 0, 0, canvas.width, canvas.height, mode);
}

/*
 * Render only a part of the wallpaper.
 *
 * `canvas` is the destination, and its pixel (i, j) stands for the screen pixel (originX + i,
 * originY + j) of a screen that is screenWidth x screenHeight. The whole canvas is filled, so
 * `canvas` can be the desktop surface itself, or a small scratch buffer holding just the dirty
 * rectangle. The result is identical, pixel for pixel, to the same area of wallpaperDraw() on
 * the full-screen canvas: the sampling positions are computed from the screen coordinates, not
 * from the canvas ones.
 */
void wallpaperDrawRegion(Canvas* canvas, int originX, int originY,
                         uint screenWidth, uint screenHeight,
                         WallpaperMode mode = wallpaperMode)
{
    uint regionWidth = canvas.width;
    uint regionHeight = canvas.height;

    if (_wallpaper.data.length < cast(size_t)_wallpaper.width * _wallpaper.height ||
        _wallpaper.width == 0 ||
        _wallpaper.height == 0 ||
        regionWidth == 0 || regionHeight == 0 ||
        screenWidth == 0 || screenHeight == 0 ||
        regionWidth > MAX_COLUMNS)
    {
        canvas.fillRect(0, 0, canvas.width, canvas.height, desktopColor);
        return;
    }

    uint dstWidth = screenWidth;
    uint dstHeight = screenHeight;

    // srcX = (x + 0.5) * scaleX + offX - 0.5, the same for y. Only the four numbers differ per mode.
    float scaleX = cast(float)_wallpaper.width / dstWidth;
    float scaleY = cast(float)_wallpaper.height / dstHeight;
    float offX = 0.0f;
    float offY = 0.0f;
    if (mode == WallpaperMode.Cover)
    {
        // The smaller of the two scales: the source area that is shown is as large as the picture
        // allows in one direction, and smaller in the other (that part is cropped)
        float scale = scaleX < scaleY ? scaleX : scaleY;
        offX = (cast(float)_wallpaper.width  - dstWidth  * scale) * 0.5f;
        offY = (cast(float)_wallpaper.height - dstHeight * scale) * 0.5f;
        scaleX = scale;
        scaleY = scale;
    }

    for (uint x = 0; x < regionWidth; x++)
        sampleAxis((cast(float)(originX + cast(int)x) + 0.5f) * scaleX + offX - 0.5f,
                   cast(int)_wallpaper.width,
                   &_colX0[x], &_colX1[x], &_colFx[x]);

    for (uint y = 0; y < regionHeight; y++)
    {
        int y0, y1;
        float fy;
        sampleAxis((cast(float)(originY + cast(int)y) + 0.5f) * scaleY + offY - 0.5f,
                   cast(int)_wallpaper.height, &y0, &y1, &fy);

        const(uint)* row0 = _wallpaper.data.ptr + cast(size_t)y0 * _wallpaper.width;
        const(uint)* row1 = _wallpaper.data.ptr + cast(size_t)y1 * _wallpaper.width;

        for (uint x = 0; x < regionWidth; x++)
        {
            float fx = _colFx[x];
            uint c00 = row0[_colX0[x]];
            uint c10 = row0[_colX1[x]];
            uint c01 = row1[_colX0[x]];
            uint c11 = row1[_colX1[x]];

            float w00 = (1.0f - fx) * (1.0f - fy);
            float w10 = fx * (1.0f - fy);
            float w01 = (1.0f - fx) * fy;
            float w11 = fx * fy;

            uint b = cast(uint)((c00 & 0xFF) * w00 + (c10 & 0xFF) * w10 +
                                (c01 & 0xFF) * w01 + (c11 & 0xFF) * w11);
            uint g = cast(uint)(((c00 >> 8) & 0xFF) * w00 + ((c10 >> 8) & 0xFF) * w10 +
                                ((c01 >> 8) & 0xFF) * w01 + ((c11 >> 8) & 0xFF) * w11);
            uint r = cast(uint)(((c00 >> 16) & 0xFF) * w00 + ((c10 >> 16) & 0xFF) * w10 +
                                ((c01 >> 16) & 0xFF) * w01 + ((c11 >> 16) & 0xFF) * w11);
            uint a = cast(uint)(((c00 >> 24) & 0xFF) * w00 + ((c10 >> 24) & 0xFF) * w10 +
                                ((c01 >> 24) & 0xFF) * w01 + ((c11 >> 24) & 0xFF) * w11);

            canvas.setPixel(x, y, (a << 24) | (r << 16) | (g << 8) | b);
        }
    }
}
