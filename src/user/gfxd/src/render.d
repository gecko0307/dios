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

module render;

/**
 * The compositor. Two buffers, both the size of the screen, in ordinary memory:
 *
 *   renderScene   desktop + windows, WITHOUT the mouse cursor
 *   renderScreen  what the screen shows: the scene plus the cursor; this is what is presented
 *
 * Three kinds of update, because they cost very differently:
 *
 *   renderFrame()        the layout changed (window added/removed/raised, focus, screen regained):
 *                        recompose everything, copy it to renderScreen, present it all.
 *   renderFlushDamage()  a window drew something (GFX_EV_SURFACE_DAMAGE): the changed
 *                        rectangles are collected with renderAddDamage(); this recomposes,
 *                        copies and presents only their bounding box.
 *   renderCursorMove()   only the mouse moved: restore the pixels under the old cursor from
 *                        the scene, draw the cursor at the new place, present just those two
 *                        small rectangles.
 *
 * Further steps when this is not fast enough: keep a LIST of damage rectangles instead of one
 * bounding box (two animated windows far apart currently cost the area between them), and
 * skip windows that are completely covered.
 *
 * Image loading, fonts, window decorations, alpha blending: all of that goes here.
 */

import ulib.sys.dios;
import ulib.gfx;
import wm;
import cursor;
import tgafile;

enum uint COLOR_DESKTOP      = 0x00203A5A;

// Dark blue window theme
enum uint COLOR_FRAME        = 0x001E2D48;
enum uint COLOR_FRAME_FOCUS  = 0x001E2D48;
enum uint COLOR_OUTLINE      = 0x00212121;
enum uint COLOR_CLOSE        = 0x00DC5050;
enum uint COLOR_CLOSE_X      = 0x00FFFFFF;
enum uint COLOR_TITLE        = 0x00FFFFFF; // title text of the window that has the keyboard, and of the others
enum uint COLOR_TITLE_INACTIVE = 0x00CCCCCC;
enum int  TITLE_PAD          = 4;          // between the left edge of the drawable area and the title text
enum uint COLOR_BUTTON       = 0x00C4C4C4; // minimize and maximize buttons, when there is no picture for them
enum uint COLOR_BUTTON_GLYPH = 0x00CCCCCC;
enum int  WINDOW_CORNER_SAMPLES = 4;
enum int  WINDOW_CORNER_RADIUS_MAX = 10;

// Set before renderInit(), for example from the compositor configuration.
__gshared int renderCornerRadius = 4;
private __gshared int windowCornerMaskRadius;
private __gshared ubyte* windowCornerMask;
private __gshared uint* windowCornerBackground;

__gshared Canvas renderScene;       // desktop and windows, no cursor
__gshared Canvas renderScreen;      // scene + cursor: what is presented
__gshared bool renderVisible;       // does the server have the screen? (GFX_EV_VISIBLE)
__gshared bool renderCursorDrawn;   // is there a cursor in renderScreen, and where:
__gshared int renderCursorX;       // ... the rectangle it covers on the screen (clipped to it)
__gshared int renderCursorY;
__gshared int renderCursorW;
__gshared int renderCursorH;

// Pending damage: bounding box in screen coordinates, half open [x0, x1) x [y0, y1)
__gshared bool renderHasDamage;
__gshared int renderDx0;
__gshared int renderDy0;
__gshared int renderDx1;
__gshared int renderDy1;

__gshared bool haveCursor;

// Title bar buttons, from /etc/gfxd/*.tga (0xAARRGGBB, straight alpha). Each is optional: without its file
// (have is false) renderDecoration draws a plain button itself.
//   win-close.tga      close
//   win-minimize.tga   minimize
//   win-maximize.tga   maximize
//   win-restore.tga    restore, shown instead of the maximize button while the window is maximized.
//                      Without it win-maximize.tga is used for that, too
enum int BTN_CLOSE    = 0;
enum int BTN_MINIMIZE = 1;
enum int BTN_MAXIMIZE = 2;
enum int BTN_RESTORE  = 3;
enum int BTN_KINDS    = 4;

struct ButtonImage
{
    ImageBGRA image;
    bool have;
}

__gshared ButtonImage[BTN_KINDS] buttonImages;

private __gshared const(char)*[BTN_KINDS] buttonFiles = [
    "/etc/gfxd/win-close.tga".ptr,
    "/etc/gfxd/win-minimize.tga".ptr,
    "/etc/gfxd/win-maximize.tga".ptr,
    "/etc/gfxd/win-restore.tga".ptr,
];

private bool loadButton(int kind)
{
    ImageBGRA* img = &buttonImages[kind].image;
    // A missing file is nothing to complain about: there is a built-in button
    if (!loadTGAFile(buttonFiles[kind], img, false))
        return false;
    if (img.width == 0 || img.height == 0 || img.data.length < img.width * img.height * 4)
    {
        ufree(img.data.ptr);
        *img = ImageBGRA.init;
        return false;
    }
    return true;
}

private void loadButtons()
{
    for (int kind = 0; kind < BTN_KINDS; kind++)
        buttonImages[kind].have = loadButton(kind);
}

private void deleteButtons()
{
    for (int kind = 0; kind < BTN_KINDS; kind++)
    {
        if (buttonImages[kind].have)
            ufree(buttonImages[kind].image.data.ptr);
        buttonImages[kind] = ButtonImage.init;
    }
}

// Title bars are text-rendered from the system TrueType font when it is available.
__gshared TextFont titleFont;
__gshared bool haveFont;

private void loadFont()
{
    haveFont = false;
    if (!textFontLoad(&titleFont, "/etc/fonts/Inter/Inter-18pt-Medium.ttf".ptr))
    {
        uprintf("Warning: could not load /etc/fonts/Inter/Inter-18pt-Medium.ttf; window titles hidden\n");
        return;
    }
    haveFont = true;
    
    textSetHeight(16, 16);
}

private void deleteFont()
{
    textFontDispose(&titleFont);
    titleFont = TextFont.init;
    haveFont = false;
}

private bool renderAlloc(Canvas* c, uint width, uint height)
{
    void* mem = umalloc(cast(size_t)width * cast(size_t)height * 4);
    if (mem is null)
        return false;
    c.pixels = cast(uint*)mem;
    c.width = cast(int)width;
    c.height = cast(int)height;
    c.stride = cast(int)width;
    c.clear(COLOR_DESKTOP);
    return true;
}

private bool renderRealloc(Canvas* c, uint width, uint height)
{
    void* mem = urealloc(c.pixels, cast(size_t)width * cast(size_t)height * 4);
    if (mem is null)
        return false;
    c.pixels = cast(uint*)mem;
    c.width = cast(int)width;
    c.height = cast(int)height;
    c.stride = cast(int)width;
    c.clear(COLOR_DESKTOP);
    return true;
}

/// Allocates both buffers. False if there is no memory for them.
bool renderInit(uint width, uint height)
{
    if (renderCornerRadius < 0 || renderCornerRadius > WINDOW_CORNER_RADIUS_MAX)
    {
        uprintf("gfxd: invalid window corner radius\n");
        return false;
    }
    if (!renderInitCornerMask())
    {
        uprintf("gfxd: could not allocate window corner data\n");
        return false;
    }

    renderCursorDrawn = false;
    haveCursor = loadCursor();
    loadButtons();
    loadFont();
    return renderAlloc(&renderScene, width, height) &&
           renderAlloc(&renderScreen, width, height);
}

///
bool renderResize(uint width, uint height)
{
    Canvas newScene, newScreen;
    if (!renderAlloc(&newScene, width, height))
        return false;
    if (!renderAlloc(&newScreen, width, height))
    {
        ufree(newScene.pixels);
        return false;
    }
    ufree(renderScene.pixels);
    ufree(renderScreen.pixels);
    renderScene = newScene;
    renderScreen = newScreen;
    renderCursorDrawn = false;
    renderHasDamage = false;            // old bounding box may lie outside the new size; a full frame follows
    return true;
}

/// Releases rendering resources.
void renderRelease()
{
    deleteCursor();
    deleteButtons();
    deleteFont();
    if (windowCornerBackground !is null)
    {
        ufree(windowCornerBackground);
        windowCornerBackground = null;
    }
    if (windowCornerMask !is null)
    {
        ufree(windowCornerMask);
        windowCornerMask = null;
    }
    windowCornerMaskRadius = 0;
}

// Alpha blending of a cursor pixel (0xAARRGGBB, straight alpha) over a screen pixel.
// x / 255 rounded to nearest, without a division.
private uint div255(uint x) @nogc nothrow
{
    x += 128;
    return (x + (x >> 8)) >> 8;
}

private uint blendCursorPixel(uint src, uint dst) @nogc nothrow
{
    uint a = src >> 24;
    uint ia = 255 - a;
    uint r = div255(((src >> 16) & 0xFF) * a + ((dst >> 16) & 0xFF) * ia);
    uint g = div255(((src >> 8) & 0xFF) * a + ((dst >> 8) & 0xFF) * ia);
    uint b = div255((src & 0xFF) * a + (dst & 0xFF) * ia);
    return (r << 16) | (g << 8) | b;
}

private uint blendWindowOpacityPixel(uint src, uint dst, uint opacity) @nogc nothrow
{
    uint inverse = 255 - opacity;
    // Red and blue occupy separate 16-bit lanes; each weighted sum is at most 255 * 255.
    uint rb = (src & 0x00FF00FF) * opacity + (dst & 0x00FF00FF) * inverse;
    rb += 0x00800080;
    rb += (rb >> 8) & 0x00FF00FF;
    rb = (rb >> 8) & 0x00FF00FF;
    uint green = div255(((src >> 8) & 0xFF) * opacity + ((dst >> 8) & 0xFF) * inverse);
    return rb | (green << 8);
}

private int windowCornerRadiusFor(const(WmWindow)* w)
{
    if (!wmDecorated(w) || w.maximized)
        return 0;

    int radius = windowCornerMaskRadius;
    if (radius > wmFrameW(w) / 2)
        radius = wmFrameW(w) / 2;
    if (radius > wmFrameH(w) / 2)
        radius = wmFrameH(w) / 2;
    return radius;
}

private uint sampledCornerCoverage(int x, int y, int radius)
{
    int radius8 = radius * 8;
    int inside = 0;
    for (int sy = 0; sy < WINDOW_CORNER_SAMPLES; sy++)
    {
        int dy = (y - radius) * 8 + sy * 2 + 1;
        for (int sx = 0; sx < WINDOW_CORNER_SAMPLES; sx++)
        {
            int dx = (x - radius) * 8 + sx * 2 + 1;
            if (dx * dx + dy * dy <= radius8 * radius8)
                inside++;
        }
    }
    return cast(uint)((inside * 255 + 8) / (WINDOW_CORNER_SAMPLES * WINDOW_CORNER_SAMPLES));
}

private bool renderInitCornerMask()
{
    windowCornerMaskRadius = renderCornerRadius;
    if (windowCornerMaskRadius == 0)
        return true;

    size_t radius = cast(size_t)windowCornerMaskRadius;
    size_t maskSize = radius * radius;
    windowCornerMask = cast(ubyte*)umalloc(maskSize);
    if (windowCornerMask is null)
        return false;

    windowCornerBackground = cast(uint*)umalloc(4 * maskSize * uint.sizeof);
    if (windowCornerBackground is null)
    {
        ufree(windowCornerMask);
        windowCornerMask = null;
        return false;
    }

    for (int y = 0; y < windowCornerMaskRadius; y++)
        for (int x = 0; x < windowCornerMaskRadius; x++)
            windowCornerMask[y * windowCornerMaskRadius + x] =
                cast(ubyte)sampledCornerCoverage(x, y, windowCornerMaskRadius);
    return true;
}

private uint cornerCoverage(int x, int y, int radius)
{
    if (radius == windowCornerMaskRadius)
        return windowCornerMask[y * windowCornerMaskRadius + x];
    return sampledCornerCoverage(x, y, radius);
}

// Blends an image (0xAARRGGBB, straight alpha) onto `c` with its top left corner at x, y. Only the
// part inside the rectangle clipX, clipY, clipW, clipH (and inside `c`) is drawn.
private void renderBlendImage(Canvas* c, const(uint)* img, int iw, int ih, int x, int y,
                              int clipX, int clipY, int clipW, int clipH)
{
    int x0 = x;
    int y0 = y;
    int x1 = x + iw;
    int y1 = y + ih;
    if (x0 < clipX) x0 = clipX;
    if (y0 < clipY) y0 = clipY;
    if (x1 > clipX + clipW) x1 = clipX + clipW;
    if (y1 > clipY + clipH) y1 = clipY + clipH;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > c.width) x1 = c.width;
    if (y1 > c.height) y1 = c.height;
    if (x0 >= x1 || y0 >= y1)
        return;

    for (int yy = y0; yy < y1; yy++)
    {
        const(uint)* src = img + cast(size_t)(yy - y) * cast(size_t)iw - x;
        uint* dst = c.pixels + cast(size_t)yy * cast(size_t)c.stride;
        for (int xx = x0; xx < x1; xx++)
        {
            uint pix = src[xx];
            uint a = pix >> 24;
            if (a == 0)
                continue;
            dst[xx] = (a == 255) ? (pix & 0x00FFFFFF) : blendCursorPixel(pix, dst[xx]);
        }
    }
}

// Which cursor the mouse has now: the arrow, or a resize arrow over a resize handle or while resizing.
private int renderCursorKind()
{
    int e = wmCursorEdges();
    if (e == 0)
        return CURSOR_ARROW;
    if (e == WM_EDGE_L || e == WM_EDGE_R)
        return CURSOR_EW;
    if (e == WM_EDGE_T || e == WM_EDGE_B)
        return CURSOR_NS;
    if (e == (WM_EDGE_L | WM_EDGE_T) || e == (WM_EDGE_R | WM_EDGE_B))
        return CURSOR_NWSE;
    return CURSOR_NESW;
}

// Draws the cursor for a mouse at mx, my into renderScreen: clip once, then walk rows (no per-pixel checks).
// Pixels are alpha blended over the scene: alpha 0 leaves the screen alone, 255 replaces it,
// anything in between (anti-aliased edges, shadows) mixes the two.
// Remembers what it covered (renderCursor*), because the picture it draws changes with the kind of cursor.
private void renderCursorDraw(int mx, int my)
{
    renderCursorDrawn = false;
    const(CursorImage)* img = cursorFor(renderCursorKind());
    if (img is null)
        // TODO: draw a fallback cursor
        return;

    int w = cast(int)img.width;
    int h = cast(int)img.height;
    int x = mx - img.hotX;
    int y = my - img.hotY;
    int cx0 = (x < 0) ? -x : 0;
    int cy0 = (y < 0) ? -y : 0;
    int cx1 = (x + w > renderScreen.width) ? renderScreen.width - x : w;
    int cy1 = (y + h > renderScreen.height) ? renderScreen.height - y : h;
    if (cx1 <= cx0 || cy1 <= cy0)
        return;                             // all of it is off the screen

    for (int cy = cy0; cy < cy1; cy++)
    {
        const(uint)* src = img.pixels.ptr + cy * w;
        uint* dst = renderScreen.pixels + cast(size_t)(y + cy) * cast(size_t)renderScreen.stride + x;
        for (int cx = cx0; cx < cx1; cx++)
        {
            uint pix = src[cx];
            uint a = pix >> 24;
            if (a == 0)
                continue;
            dst[cx] = (a == 255) ? (pix & 0x00FFFFFF) : blendCursorPixel(pix, dst[cx]);
        }
    }
    renderCursorDrawn = true;
    renderCursorX = x + cx0;
    renderCursorY = y + cy0;
    renderCursorW = cx1 - cx0;
    renderCursorH = cy1 - cy0;
}

// Copies a rectangle of renderScreen to the screen. (Does nothing while the shell has it.)
private void renderPresentRect(int x, int y, int w, int h)
{
    GfxRect r;
    r.x = x;
    r.y = y;
    r.w = w;
    r.h = h;
    ugfxServerPresent(renderScreen.pixels, &r, 0);
}

// Draws a title bar button of kind `kind` into the square at bx, by (WM_BUTTON_SIZE wide): its picture, centered in
// the square (and cut off by it if it is bigger), or a built-in one if there is no picture.
private void renderButton(Canvas* c, int kind, int bx, int by)
{
    // Restore without a picture of its own looks like maximize
    int pic = kind;
    if (pic == BTN_RESTORE && !buttonImages[BTN_RESTORE].have)
        pic = BTN_MAXIMIZE;

    if (buttonImages[pic].have)
    {
        ImageBGRA* img = &buttonImages[pic].image;
        int iw = cast(int)img.width;
        int ih = cast(int)img.height;
        renderBlendImage(c, cast(const(uint)*)img.data.ptr, iw, ih,
                         bx + (WM_BUTTON_SIZE - iw) / 2, by + (WM_BUTTON_SIZE - ih) / 2,
                         bx, by, WM_BUTTON_SIZE, WM_BUTTON_SIZE);
        return;
    }

    enum int S = WM_BUTTON_SIZE;
    if (kind == BTN_CLOSE)
    {
        c.fillRect(bx + 2, by + 2, S - 4, S - 4, COLOR_CLOSE);
        c.line(bx + 6, by + 6, bx + S - 7, by + S - 7, COLOR_CLOSE_X);
        c.line(bx + S - 7, by + 6, bx + 6, by + S - 7, COLOR_CLOSE_X);
        return;
    }

    c.fillRect(bx + 2, by + 2, S - 4, S - 4, COLOR_BUTTON);
    if (kind == BTN_MINIMIZE)
    {
        c.fillRect(bx + 6, by + S - 8, S - 12, 2, COLOR_BUTTON_GLYPH);
    }
    else if (kind == BTN_MAXIMIZE)
    {
        c.rect(bx + 6, by + 6, S - 12, S - 12, COLOR_BUTTON_GLYPH);
        c.line(bx + 7, by + 7, bx + S - 8, by + 7, COLOR_BUTTON_GLYPH);       // thick top edge
    }
    else
    {
        // restore: two overlapping windows
        c.rect(bx + 8, by + 6, S - 14, S - 14, COLOR_BUTTON_GLYPH);
        c.fillRect(bx + 6, by + 8, S - 14, S - 14, COLOR_BUTTON);
        c.rect(bx + 6, by + 8, S - 14, S - 14, COLOR_BUTTON_GLYPH);
    }
}

// Writes the title of a window on its title bar, vertically centered with the buttons. A title that does not fit before
// the buttons is cut off and ends with "...".
private void renderTitle(Canvas* c, const(WmWindow)* w, bool focused, int rx, int ry)
{
    if (!haveFont)
        return;
    uint length = 0;
    while (length < w.title.length && w.title[length] != 0)
        length++;
    if (length == 0)
        return;

    int x = w.x + TITLE_PAD;
    int availableWidth = wmButtonsLeft(w) - TITLE_PAD - x;
    if (availableWidth <= 0)
        return;

    char[GFX_WM_TITLE_MAX + 1] shown;
    if (textMeasure(&titleFont, w.title[0..length]) <= availableWidth)
    {
        if (!textDraw(&titleFont, c, w.title[0..length], x - rx,
                      wmCloseY(w) + (WM_BUTTON_SIZE - textLineHeight) / 2 - ry,
                      focused ? COLOR_TITLE : COLOR_TITLE_INACTIVE))
            uprintf("gfxd: could not rasterize a window title\n");
        return;
    }

    uint maxKeep = length > 3 ? length - 3 : 0;
    uint bestKeep = 0;
    for (uint keep = 0; keep <= maxKeep; keep++)
    {
        for (uint i = 0; i < keep; i++)
            shown[i] = w.title[i];
        uint n = keep;
        shown[n++] = '.';
        shown[n++] = '.';
        shown[n++] = '.';
        if (textMeasure(&titleFont, shown[0..n]) <= availableWidth)
            bestKeep = keep;
    }
    uint n = 0;
    if (bestKeep != 0 || textMeasure(&titleFont, "...") <= availableWidth)
    {
        for (uint i = 0; i < bestKeep; i++)
            shown[i] = w.title[i];
        n = bestKeep;
        shown[n++] = '.';
        shown[n++] = '.';
        shown[n++] = '.';
    }
    else
    {
        for (uint i = 1; i <= length; i++)
            if (textMeasure(&titleFont, w.title[0..i]) <= availableWidth)
                n = i;
        if (n == 0)
            return;
        for (uint i = 0; i < n; i++)
            shown[i] = w.title[i];
    }

    int y = wmCloseY(w) + (WM_BUTTON_SIZE - textLineHeight) / 2;
    if (!textDraw(&titleFont, c, shown[0..n], x - rx, y - ry,
                  focused ? COLOR_TITLE : COLOR_TITLE_INACTIVE))
        uprintf("gfxd: could not rasterize a window title\n");
}

// The frame of a window: a black outline, then border and title bar in one colour, and the buttons on the title bar:
// the title, close, maximize or restore, minimize (see renderButton; which of them the window has is up to wm.d).
// `c` is a view of the scene that starts at rx, ry: coordinates are shifted by that.
private void renderDecoration(Canvas* c, const(WmWindow)* w, bool focused, int rx, int ry)
{
    // The outline is the outermost wmOutlineW() pixels of the frame: the whole frame in its colour,
    // then the inside of it in the colour of the frame.
    int fx = wmFrameX(w) - rx;
    int fy = wmFrameY(w) - ry;
    c.fillRect(fx, fy, wmFrameW(w), wmFrameH(w), COLOR_OUTLINE);
    int ol = wmOutlineW(w);                 // 0 when maximized
    c.fillRect(fx + ol, fy + ol, wmFrameW(w) - 2 * ol, wmFrameH(w) - 2 * ol,
               focused ? COLOR_FRAME_FOCUS : COLOR_FRAME);

    // The buttons are the WM_BUTTON_SIZE squares that wmHitPart() reacts to
    renderTitle(c, w, focused, rx, ry);
    int by = wmCloseY(w) - ry;
    renderButton(c, BTN_CLOSE, wmCloseX(w) - rx, by);
    if (wmHasMaximizeButton(w))
        renderButton(c, w.maximized ? BTN_RESTORE : BTN_MAXIMIZE, wmMaximizeX(w) - rx, by);
    if (wmHasMinimizeButton(w))
        renderButton(c, BTN_MINIMIZE, wmMinimizeX(w) - rx, by);
}

// Draws a whole window into the screen buffer, then blends it over the scene.
private void renderOpacityWindow(Canvas* c, const(WmWindow)* w, bool focused, int rx, int ry)
{
    int x0 = wmFrameX(w) - rx;
    int y0 = wmFrameY(w) - ry;
    int x1 = x0 + wmFrameW(w);
    int y1 = y0 + wmFrameH(w);
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > c.width) x1 = c.width;
    if (y1 > c.height) y1 = c.height;
    if (x0 >= x1 || y0 >= y1)
        return;

    int screenX = rx + x0;
    int screenY = ry + y0;
    Canvas overlay = renderScreen.sub(screenX, screenY, x1 - x0, y1 - y0);
    if (!overlay.valid())
        return;
    if (wmDecorated(w))
        renderDecoration(&overlay, w, focused, screenX, screenY);
    overlay.blitRect(&w.canvas, screenX - w.x, screenY - w.y,
                     overlay.width, overlay.height, 0, 0);

    int radius = windowCornerRadiusFor(w);
    int fx = wmFrameX(w);
    int fy = wmFrameY(w);
    int fw = wmFrameW(w);
    int fh = wmFrameH(w);
    for (int row = 0; row < overlay.height; row++)
    {
        const(uint)* src = overlay.pixels + cast(size_t)row * cast(size_t)overlay.stride;
        uint* dst = c.pixels + cast(size_t)(y0 + row) * cast(size_t)c.stride + x0;
        int sy = screenY + row;
        bool top = radius != 0 && sy < fy + radius;
        bool bottom = radius != 0 && sy >= fy + fh - radius;
        if (!top && !bottom)
        {
            for (int col = 0; col < overlay.width; col++)
                dst[col] = blendWindowOpacityPixel(src[col], dst[col], w.opacity);
            continue;
        }

        int cy = top ? sy - fy : fy + fh - 1 - sy;
        int leftEnd = fx + radius - screenX;
        if (leftEnd < 0) leftEnd = 0;
        if (leftEnd > overlay.width) leftEnd = overlay.width;
        int rightStart = fx + fw - radius - screenX;
        if (rightStart < 0) rightStart = 0;
        if (rightStart > overlay.width) rightStart = overlay.width;

        for (int col = 0; col < leftEnd; col++)
        {
            int cx = screenX + col - fx;
            uint coverage = cornerCoverage(cx, cy, radius);
            uint opacity = (w.opacity * coverage + 127) / 255;
            dst[col] = blendWindowOpacityPixel(src[col], dst[col], opacity);
        }
        for (int col = leftEnd; col < rightStart; col++)
            dst[col] = blendWindowOpacityPixel(src[col], dst[col], w.opacity);
        for (int col = rightStart; col < overlay.width; col++)
        {
            int cx = fx + fw - 1 - (screenX + col);
            uint coverage = cornerCoverage(cx, cy, radius);
            uint opacity = (w.opacity * coverage + 127) / 255;
            dst[col] = blendWindowOpacityPixel(src[col], dst[col], opacity);
        }
    }
}

// Draw an opaque window directly, retaining just its corner pixels to restore or antialias against the scene.
private void renderOpaqueWindow(Canvas* c, const(WmWindow)* w, bool focused, int rx, int ry)
{
    int radius = windowCornerRadiusFor(w);
    size_t radiusStride = cast(size_t)windowCornerMaskRadius;
    int fx = wmFrameX(w);
    int fy = wmFrameY(w);
    int fw = wmFrameW(w);
    int fh = wmFrameH(w);

    if (radius != 0)
    {
        for (int corner = 0; corner < 4; corner++)
        {
            bool right = (corner & 1) != 0;
            bool bottom = (corner & 2) != 0;
            for (int cy = 0; cy < radius; cy++)
            {
                int sy = bottom ? fy + fh - radius + cy : fy + cy;
                for (int cx = 0; cx < radius; cx++)
                {
                    int sx = right ? fx + fw - radius + cx : fx + cx;
                    if (sx < rx || sy < ry || sx >= rx + c.width || sy >= ry + c.height)
                        continue;
                    size_t dst = cast(size_t)(sy - ry) * cast(size_t)c.stride + (sx - rx);
                    size_t save = cast(size_t)corner * radiusStride * radiusStride +
                        cast(size_t)cy * radiusStride + cx;
                    windowCornerBackground[save] = c.pixels[dst];
                }
            }
        }
    }

    if (wmDecorated(w))
        renderDecoration(c, w, focused, rx, ry);
    c.blit(&w.canvas, w.x - rx, w.y - ry);

    if (radius == 0)
        return;

    for (int corner = 0; corner < 4; corner++)
    {
        bool right = (corner & 1) != 0;
        bool bottom = (corner & 2) != 0;
        for (int cy = 0; cy < radius; cy++)
        {
            int sy = bottom ? fy + fh - radius + cy : fy + cy;
            for (int cx = 0; cx < radius; cx++)
            {
                int sx = right ? fx + fw - radius + cx : fx + cx;
                if (sx < rx || sy < ry || sx >= rx + c.width || sy >= ry + c.height)
                    continue;

                size_t dst = cast(size_t)(sy - ry) * cast(size_t)c.stride + (sx - rx);
                size_t save = cast(size_t)corner * radiusStride * radiusStride +
                    cast(size_t)cy * radiusStride + cx;
                int maskX = right ? radius - 1 - cx : cx;
                int maskY = bottom ? radius - 1 - cy : cy;
                uint coverage = cornerCoverage(maskX, maskY, radius);
                if (coverage == 0)
                    c.pixels[dst] = windowCornerBackground[save];
                else if (coverage != 255)
                    c.pixels[dst] = blendWindowOpacityPixel(c.pixels[dst], windowCornerBackground[save], coverage);
            }
        }
    }
}

// Recomposes the part rx, ry, rw, rh (inside the screen) of the scene: desktop first, then the
// windows back to front. Everything is drawn on a clipped view of the scene (Canvas.sub), so a
// window that only partly overlaps the rectangle just contributes its overlapping part.
private void renderScenePart(int rx, int ry, int rw, int rh)
{
    Canvas c = renderScene.sub(rx, ry, rw, rh);
    if (!c.valid())
        return;
    c.clear(COLOR_DESKTOP);
    for (int i = 0; i < wmCount; i++)
    {
        int idx = wmOrder[i];
        WmWindow* w = &wmWindows[idx];
        if (w.hidden || w.minimized || w.opacity == 0)
            continue;
        if (w.opacity != 255)
        {
            renderOpacityWindow(&c, w, idx == wmFocus, rx, ry);
            continue;
        }
        renderOpaqueWindow(&c, w, idx == wmFocus, rx, ry);
    }
}

/// A window changed: x, y, w, h in SCREEN coordinates. Collected until renderFlushDamage().
void renderAddDamage(int x, int y, int w, int h)
{
    int x0 = (x < 0) ? 0 : x;
    int y0 = (y < 0) ? 0 : y;
    int x1 = (x + w > renderScreen.width) ? renderScreen.width : x + w;
    int y1 = (y + h > renderScreen.height) ? renderScreen.height : y + h;
    if (x0 >= x1 || y0 >= y1)
        return;
    if (!renderHasDamage)
    {
        renderHasDamage = true;
        renderDx0 = x0;
        renderDy0 = y0;
        renderDx1 = x1;
        renderDy1 = y1;
        return;
    }
    if (x0 < renderDx0) renderDx0 = x0;
    if (y0 < renderDy0) renderDy0 = y0;
    if (x1 > renderDx1) renderDx1 = x1;
    if (y1 > renderDy1) renderDy1 = y1;
}

/// Recomposes the whole picture and presents all of it.
void renderFrame(bool renderCursor = true)
{
    renderHasDamage = false;            // everything is redrawn anyway
    renderScenePart(0, 0, renderScene.width, renderScene.height);

    // The kernel does not draw the mouse cursor while we have the screen: it is ours.
    renderScreen.blit(&renderScene, 0, 0);
    if (renderCursor)
        renderCursorDraw(wmMouseX, wmMouseY);
    ugfxServerPresent(renderScreen.pixels, null, 0);
}

/// Recomposes, copies and presents only what renderAddDamage() collected.
void renderFlushDamage(bool renderCursor = true)
{
    if (!renderHasDamage)
        return;
    renderHasDamage = false;
    int x = renderDx0;
    int y = renderDy0;
    int w = renderDx1 - renderDx0;
    int h = renderDy1 - renderDy0;

    renderScenePart(x, y, w, h);
    renderScreen.blitRect(&renderScene, x, y, w, h, x, y);

    if (renderCursor)
    {
        // The copy wiped the cursor if it was in there: put it back where it was drawn (a pending
        // mouse move is renderCursorMove's business)
        if (renderCursorDrawn && renderCursorX < x + w && renderCursorX + renderCursorW > x
            && renderCursorY < y + h && renderCursorY + renderCursorH > y)
            renderCursorDraw(wmMouseX, wmMouseY);
    }
    
    renderPresentRect(x, y, w, h);
}

/// Only the mouse moved: update just the pixels around the old and the new cursor.
/// Call renderFrame() first at least once (and whenever the scene changes).
void renderCursorMove(bool renderCursor = true)
{
    if (renderCursorDrawn)
    {
        // erase: put the scene back under the old cursor
        int ox = renderCursorX;
        int oy = renderCursorY;
        int ow = renderCursorW;
        int oh = renderCursorH;
        renderScreen.blitRect(&renderScene, ox, oy, ow, oh, ox, oy);
        if (renderCursor)
            renderCursorDraw(wmMouseX, wmMouseY);
        renderPresentRect(ox, oy, ow, oh);
    }
    else if (renderCursor)
        renderCursorDraw(wmMouseX, wmMouseY);
    
    if (renderCursorDrawn)
        renderPresentRect(renderCursorX, renderCursorY, renderCursorW, renderCursorH);
}
