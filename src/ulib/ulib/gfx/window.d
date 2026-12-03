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

module ulib.gfx.window;

/**
 * The application side of the graphics server.
 *
 *     Window win;
 *     if (!windowCreate(&win, 320, 240)) ...        // a drawable area
 *     win.canvas.fillRect(10, 10, 50, 50, rgb(255, 0, 0));
 *     windowCommit(&win);                           // "I changed something, show it"
 *     GfxEvent ev;
 *     while (windowPoll(&win, &ev, 16)) ...         // input and friends, up to 16 ms wait
 *     windowClose(&win);
 *
 * Resizing: windowResize() changes the size of the window (its canvas is replaced: do not keep
 * canvas.pixels or Canvas copies across it). windowSetResizable() lets the USER do it by dragging
 * the edges; windowPoll() then resizes the window by itself and passes GFX_EV_RESIZE on, so the
 * program can redraw. See windowSetResizable().
 *
 * Without a graphics server (or while the shell has the screen) all of this still works,
 * but nothing is displayed. The memory of the window is freed when the program ends.
 */

import ulib.gfx.proto;
import ulib.gfx.canvas;

struct Window
{
    uint id;                // kernel surface id, 0 = not open
    Canvas canvas;          // draw here
    bool serverRunning;     // is a graphics server running? (kept up to date by windowPoll)
    uint flags;             // GFX_WIN_* requested from the window manager (see windowSetHints)
    int posX, posY;         // ... and the position that goes with GFX_WIN_POSITION
    ubyte opacity;          // whole-window opacity: 0 transparent, 255 opaque
    uint minW, minH;        // size limits for the user resizing the window, 0: none (see windowSetSizeLimits)
    uint maxW, maxH;
    char[GFX_WM_TITLE_MAX + 1] title;
}

extern(C):

// Sends the window's flags and position to the server. Silently does nothing without one.
private void windowSendHints(Window* win) @nogc nothrow
{
    if (win.id == 0)
        return;
    GfxEvent e;
    e.type = GFX_EV_WM_HINTS;
    e.a = cast(int)win.flags;
    e.b = win.posX;
    e.c = win.posY;
    ugfxSend(win.id, &e);
}

private void windowSendLimits(Window* win) @nogc nothrow
{
    if (win.id == 0)
        return;
    GfxEvent e;
    e.type = GFX_EV_WM_LIMITS;
    e.a = cast(int)win.minW;
    e.b = cast(int)win.minH;
    e.c = cast(int)win.maxW;
    e.d = cast(int)win.maxH;
    ugfxSend(win.id, &e);
}

private void windowSendOpacity(Window* win) @nogc nothrow
{
    if (win.id == 0)
        return;
    GfxEvent e;
    e.type = GFX_EV_WM_OPACITY;
    e.a = win.opacity;
    ugfxSend(win.id, &e);
}

private void windowSendTitle(Window* win) @nogc nothrow
{
    if (win.id == 0)
        return;

    // The title goes in chunks of GFX_WM_TITLE_CHUNK bytes (see "Window titles" in ulib.gfx.proto)
    uint length = 0;
    while (length < GFX_WM_TITLE_MAX && win.title[length] != 0)
        length++;
    uint chunks = (length + GFX_WM_TITLE_CHUNK - 1) / GFX_WM_TITLE_CHUNK;
    if (chunks == 0)
        chunks = 1;

    for (uint k = 0; k < chunks; k++)
    {
        uint[4] words;
        for (uint i = 0; i < GFX_WM_TITLE_CHUNK; i++)
        {
            uint pos = k * GFX_WM_TITLE_CHUNK + i;
            if (pos < length)
                words[i / 4] |= cast(uint)(cast(ubyte)win.title[pos]) << ((i % 4) * 8);
        }

        GfxEvent e;
        e.type = GFX_EV_WM_TITLE;
        e.a = cast(int)words[0];
        e.b = cast(int)words[1];
        e.c = cast(int)words[2];
        e.d = cast(int)words[3];
        e.reserved = k | (k + 1 == chunks ? GFX_TITLE_LAST : 0);
        if (ugfxSend(win.id, &e) != 0)
            return;                     // the rest would not make a title
    }
}

private void windowSendResizeRefused(Window* win, int w, int h) @nogc nothrow
{
    if (win.id == 0)
        return;
    GfxEvent e;
    e.type = GFX_EV_WM_RESIZE_REFUSED;
    e.a = w;
    e.b = h;
    ugfxSend(win.id, &e);
}

/**
 * Opens a window of width x height pixels (black). False if it could not be created
 * (too big, too many windows, out of memory).
 */
bool windowCreate(Window* win, uint width, uint height) @nogc nothrow
{
    GfxSurfaceDesc d;
    d.id = 0;
    d.width = width;
    d.height = height;
    d.stride = 0;
    d.pixels = null;
    d.owner = 0;
    d.replaces = 0;
    if (ugfxSurfaceCreate(&d) != 0)
        return false;

    win.id = d.id;
    win.canvas.pixels = d.pixels;
    win.canvas.width = cast(int)d.width;
    win.canvas.height = cast(int)d.height;
    win.canvas.stride = cast(int)(d.stride / 4);
    win.flags = 0;
    win.opacity = 255;
    win.posX = 0;
    win.posY = 0;
    win.minW = 0;
    win.minH = 0;
    win.maxW = 0;
    win.maxH = 0;
    win.title[] = 0;

    GfxInfo info;
    win.serverRunning = ugfxInfo(&info) == 0 && (info.flags & GFX_INFO_SERVER) != 0;
    return true;
}

/**
 * Asks the window manager to treat the window in a special way: `flags` is a combination of
 * GFX_WIN_* (0 = an ordinary window again). With GFX_WIN_POSITION the window is put at x, y
 * on the screen (its top left drawable pixel); without it x and y are ignored and the window
 * stays where it is.
 *
 * It is a request that takes effect when the server handles it. It is repeated by windowPoll()
 * whenever a server starts, so keep polling events (as every window program does).
 */
void windowSetHints(Window* win, uint flags, int x, int y) @nogc nothrow
{
    win.flags = flags & GFX_WIN_ALL;
    win.posX = x;
    win.posY = y;
    windowSendHints(win);
}

/// Moves a window that has the GFX_WIN_POSITION hint (or gives it one) to x, y on the screen.
void windowSetPosition(Window* win, int x, int y) @nogc nothrow
{
    windowSetHints(win, win.flags | GFX_WIN_POSITION, x, y);
}

/**
 * Sets the whole-window opacity: 0 is transparent, 255 is opaque. Windows start opaque.
 * The setting is retained and resent when a graphics server starts.
 */
void windowSetOpacity(Window* win, ubyte opacity) @nogc nothrow
{
    win.opacity = opacity;
    windowSendOpacity(win);
}

/**
 * Sets the window's title (what the taskbar shows). Up to GFX_WM_TITLE_MAX bytes (63) are kept, the rest is cut off;
 * the title is retained and sent again when a graphics server starts.
 */
void windowSetTitle(Window* win, const(char)[] title) @nogc nothrow
{
    win.title[] = 0;
    size_t length = title.length < GFX_WM_TITLE_MAX ? title.length : GFX_WM_TITLE_MAX;
    for (size_t i = 0; i < length; i++)
        win.title[i] = title[i];
    windowSendTitle(win);
}

/**
 * Opens a window for a desktop shell (a background, a taskbar, a widget): no frame, cannot be
 * moved by the user, always below all other windows, at x, y on the screen. The size of the
 * screen is in ugfxInfo(). Example, a 32 pixel taskbar along the bottom edge:
 *
 *     GfxInfo info;
 *     ugfxInfo(&info);
 *     windowCreateDesktop(&bar, info.width, 32, 0, info.height - 32);
 *
 * Returns false if the window could not be created, like windowCreate().
 */
bool windowCreateDesktop(Window* win, uint width, uint height, int x, int y) @nogc nothrow
{
    if (!windowCreate(win, width, height))
        return false;
    windowSetHints(win, GFX_WIN_DESKTOP, x, y);
    return true;
}

/**
 * Opens a window for a popup menu or a tooltip: no frame, cannot be moved by the user, always
 * above all other windows, at x, y on the screen. The window gets the keyboard focus when it
 * appears, so GFX_EV_FOCUS with a == 0 is the moment to close a menu: the user clicked elsewhere.
 *
 * Returns false if the window could not be created, like windowCreate().
 */
bool windowCreatePopup(Window* win, uint width, uint height, int x, int y) @nogc nothrow
{
    if (!windowCreate(win, width, height))
        return false;
    windowSetHints(win, GFX_WIN_POPUP, x, y);
    return true;
}

/**
 * Lets the user resize the window by dragging its edges and corners (on = true), or not any more.
 * It is a window hint like the others (see windowSetHints; a window with GFX_WIN_POSITION is put at
 * its position again by this call).
 *
 * The program has to cope with it: when the user resizes the window, windowPoll() makes a new canvas
 * of the new size (the old picture is kept in its top left corner), and then returns a GFX_EV_RESIZE
 * event with a, b = the new width and height, which is the moment to lay things out and draw again.
 * `win.canvas` is the current one; do not keep pixel pointers or copies of it between events.
 * Windows that are not resizable never see GFX_EV_RESIZE.
 */
void windowSetResizable(Window* win, bool on) @nogc nothrow
{
    uint flags = on ? (win.flags | GFX_WIN_RESIZABLE) : (win.flags & ~GFX_WIN_RESIZABLE);
    windowSetHints(win, flags, win.posX, win.posY);
}

/**
 * The smallest and the largest size the user can give the window by dragging (the drawable area, in
 * pixels). 0 = no limit of your own: the window manager still keeps it from becoming tiny or bigger
 * than the screen. Does not stop the program from calling windowResize() itself.
 */
void windowSetSizeLimits(Window* win, uint minW, uint minH, uint maxW, uint maxH) @nogc nothrow
{
    win.minW = minW;
    win.minH = minH;
    win.maxW = maxW;
    win.maxH = maxH;
    windowSendLimits(win);
}

/**
 * Changes the size of the window's drawable area to width x height pixels. Returns false (and
 * changes nothing) if that did not work: too big, out of memory, too many windows, or the kernel is
 * too old. True if it is that size now.
 *
 * What it does: a new surface replaces the old one (see "Resizing" in ulib.gfx.proto), so
 * `win.canvas` points to new pixels afterwards and `win.id` is a different number. The old picture is
 * copied to the top left of the new one (the rest is black) and committed, so the window never goes
 * blank; the program should draw it properly after this and commit again. The window keeps its place
 * on the screen (its top left drawable pixel).
 *
 * Works the same without a graphics server.
 */
bool windowResize(Window* win, uint width, uint height) @nogc nothrow
{
    if (win.id == 0 || width == 0 || height == 0)
        return false;
    if (cast(uint)win.canvas.width == width && cast(uint)win.canvas.height == height)
        return true;

    GfxInfo info;
    if (ugfxInfo(&info) != 0 || (info.flags & GFX_INFO_RESIZE) == 0)
        return false;

    GfxSurfaceDesc d;
    d.id = 0;
    d.width = width;
    d.height = height;
    d.stride = 0;
    d.pixels = null;
    d.owner = 0;
    d.replaces = win.id;
    if (ugfxSurfaceCreate(&d) != 0)
        return false;

    Canvas next;
    next.pixels = d.pixels;
    next.width = cast(int)d.width;
    next.height = cast(int)d.height;
    next.stride = cast(int)(d.stride / 4);
    next.blit(&win.canvas, 0, 0);

    uint old = win.id;
    win.id = d.id;
    win.canvas = next;
    windowCommit(win);                  // the server swaps surfaces when this arrives
    ugfxSurfaceDestroy(old);
    return true;
}

/// Tells the server that all of the window changed.
void windowCommit(Window* win) @nogc nothrow
{
    ugfxSurfaceCommit(win.id, null);
}

/// Tells the server that only x, y, w, h changed (cheaper when it can do something with that).
void windowCommitRect(Window* win, int x, int y, int w, int h) @nogc nothrow
{
    GfxRect r;
    r.x = x;
    r.y = y;
    r.w = w;
    r.h = h;
    ugfxSurfaceCommit(win.id, &r);
}

/**
 * The window library's part of an event, for programs that get their events from ugfxPoll() themselves
 * (several windows: call it for the Window the event is about, `ev.surface == win.id`).
 * windowPoll() calls it for every event. It
 *   - keeps `win.serverRunning` up to date (GFX_EV_SERVER) and repeats the hints when a server starts,
 *   - resizes the window when the window manager asks for it (GFX_EV_RESIZE): afterwards `win.canvas`
 *     has the new size, and ev.a, ev.b are the size the window really has (the program is free to
 *     take another size than the one asked for, or to refuse: then it is the old one).
 */
void windowHandleEvent(Window* win, GfxEvent* ev) @nogc nothrow
{
    if (ev.type == GFX_EV_SERVER)
    {
        win.serverRunning = ev.a != 0;
        // A server that starts knows nothing about us yet (hints sent before it were dropped)
        if (ev.a != 0)
        {
            if (win.flags != 0)
                windowSendHints(win);
            windowSendOpacity(win);
            if (win.minW != 0 || win.minH != 0 || win.maxW != 0 || win.maxH != 0)
                windowSendLimits(win);
            if (win.title[0] != 0)
                windowSendTitle(win);
        }
    }
    else if (ev.type == GFX_EV_RESIZE && ev.surface == win.id)
    {
        bool took = (ev.a != win.canvas.width || ev.b != win.canvas.height)
                    && windowResize(win, cast(uint)ev.a, cast(uint)ev.b);
        if (!took)
            windowSendResizeRefused(win, ev.a, ev.b);   // so that the server does not wait for an answer
        ev.a = win.canvas.width;
        ev.b = win.canvas.height;
    }
}

/**
 * The next event for this program (see GFX_EV_*). Waits up to `timeoutMs`: 0 = do not wait,
 * negative = for as long as it takes. False if there was none.
 * Typical events for a window: GFX_EV_KEY, GFX_EV_MOUSE (coordinates relative to the
 * window), GFX_EV_FOCUS, GFX_EV_CLOSE; GFX_EV_SERVER (a server started or stopped) and, for a
 * window that is resizable, GFX_EV_RESIZE (a, b = the new size, `win.canvas` has been replaced already).
 */
bool windowPoll(Window* win, GfxEvent* ev, long timeoutMs) @nogc nothrow
{
    if (ugfxPoll(ev, timeoutMs) != 1)
        return false;
    windowHandleEvent(win, ev);
    return true;
}

/// Closes the window. The canvas must not be used afterwards.
void windowClose(Window* win) @nogc nothrow
{
    if (win.id != 0)
        ugfxSurfaceDestroy(win.id);
    win.id = 0;
    win.canvas.pixels = null;
    win.canvas.width = 0;
    win.canvas.height = 0;
    win.canvas.stride = 0;
}
