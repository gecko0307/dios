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

module wm;

/**
 * Window logic of the graphics server: which windows exist, where they are, in which order
 * they overlap, who has the keyboard, and what a mouse click or a key press means.
 *
 * A "window" is a kernel surface (the client's drawable area, mapped into this program) plus a
 * position, and a frame around it: a border and a title bar ABOVE the drawable area. (x, y) is
 * the top left of the drawable area, so clients never see the decoration.
 *
 *        +---------------------------+   <- outline (WM_OUTLINE wide, black), then the frame (WM_BORDER wide)
 *        | title bar      [_][#][ X ]|   <- WM_TITLE_H high; X = close, # = maximize/restore, _ = minimize,
 *        +---------------------------+
 *        |                           |
 *        |   drawable area (x, y)    |
 *        +---------------------------+
 *
 * Windows can ask for special treatment with GFX_EV_WM_HINTS (flags GFX_WIN_*, see ulib.gfx.proto):
 *   BORDERLESS  no frame at all: the window is only its drawable area (frame == drawable area)
 *   FIXED       the title bar cannot be dragged
 *   BOTTOM      the window stays below all windows that do not have the flag (it is its own layer:
 *               raising it only brings it to the front of the BOTTOM windows; it does not
 *               grab the keyboard when it appears)
 *   TOP         the mirror image: always above everything else (popup menus, tooltips). Wins over BOTTOM
 *   POSITION    place the window at a given screen position
 * Together (GFX_WIN_DESKTOP) that is what a desktop background, a taskbar or a widget needs.
 *
 * A maximized window has no outline or border, only its title bar (wmSideW).
 *
 * The title bar shows the window's title (render.d), as much of it as fits before the buttons.
 *
 * Title bar buttons, each a WM_BUTTON_SIZE square, right to left: close, maximize / restore, minimize. A button
 * fires when the mouse is released on the button it was pressed on.
 *   close      sends the client GFX_EV_CLOSE (it decides what to do)
 *   minimize   hides the window until the taskbar restores it (only with a taskbar, see wmHasMinimizeButton)
 *   maximize   only for windows that are resizable and movable (see wmCanMaximize). The window is made to fill the
 *              work area (the screen without a full width panel at the top or bottom: the taskbar) the same way as a
 *              resize by the user: the client is asked for a size with GFX_EV_RESIZE. A maximized window cannot be
 *              moved or resized by dragging; the button turns into "restore", which brings back the old size and place.
 *
 * Mouse: dragging the title bar moves the window; a click anywhere raises the window and gives
 * it the keyboard. Everything on the drawable area is forwarded to the client.
 *
 * Resizing (windows with GFX_WIN_RESIZABLE): the outer edge of the frame is a handle, WM_GRIP_OUT
 * pixels of it outside the frame included, with corners at the ends. Dragging it does not touch the
 * surface, because a surface cannot change its size: the client is asked for a new one with
 * GFX_EV_RESIZE (one request at a time; while it is busy the latest wish is kept and sent when it
 * answers). A surface that is made to replace the window's one (GFX_EV_SURFACE_NEW, `d` = the old id,
 * see "Resizing" in ulib.gfx.proto) is held back as `nextSurface` while the old one is still shown;
 * with its first commit the window switches to it (wmSwapSurface) and the frame follows the picture.
 * When the left or top edge was dragged, the opposite edge stays where it was. Programs may also
 * replace their surface by themselves (windowResize): same thing, minus the anchor.
 *
 * This module only decides; drawing is render.d. Changes to what is on screen are reported as
 * damage rectangles (wmTakeDamage), so that render.d redraws just those.
 *
 * Hidden windows are kept mapped but do not render, receive input, or appear in the taskbar.
 * Minimized windows are kept mapped but removed from the visible stacking order. The desktop
 * taskbar receives window state through the graphics event protocol and asks us to activate one.
 * Keyboard shortcuts (Alt+Tab needs a modifier the kernel does not report yet) remain future work.
 */

import ulib.sys.dios;
import ulib.gfx;

enum int WM_MAX_WINDOWS = 32;
enum int WM_TITLE_H = 22;               // title bar height
enum int WM_BUTTON_SIZE = 20;           // title bar buttons are squares this big: close at the right end of the title bar,
enum int WM_CLOSE_SIZE = WM_BUTTON_SIZE;
enum int WM_BUTTON_GAP = 2;             // ... then maximize, then minimize, this far apart
enum int WM_BORDER = 2;
enum int WM_OUTLINE = 1;                // black line around the whole frame of a decorated window

// Snapping: while a window is dragged by its title bar, its frame edges stick to the screen edges
// and to the edges of other windows' frames when they come this close (in pixels).
enum bool WM_SNAP_DEFAULT = true;       // the hardcoded switch. Later: read it from the config and set wmSnapEnabled
enum int WM_SNAP_DIST = 10;

// Resizing. The handle is the frame's outermost WM_OUTLINE + WM_BORDER pixels, plus WM_GRIP_OUT outside of it
// (the frame is thin: this makes it easier to hit). Along an edge, the WM_GRIP_CORNER pixels at its ends are the corner.
enum int WM_GRIP_OUT = 2;
enum int WM_GRIP_CORNER = 16;
enum int WM_MIN_W = 64;                 // the user cannot make the drawable area smaller than this, whatever the client says
enum int WM_MIN_H = 32;

// Which part of a window a point is on
enum int WM_PART_NONE   = 0;
enum int WM_PART_CLIENT = 1;            // the drawable area
enum int WM_PART_TITLE  = 2;            // title bar and border
enum int WM_PART_CLOSE  = 3;            // the close button
enum int WM_PART_RESIZE = 4;            // a handle for resizing (see wmEdgesAt)
enum int WM_PART_MINIMIZE = 5;          // the minimize button
enum int WM_PART_MAXIMIZE = 6;          // the maximize button (restore, if the window is maximized)

// Edges of a window that are being dragged (a mask)
enum int WM_EDGE_L = 1;
enum int WM_EDGE_R = 2;
enum int WM_EDGE_T = 4;
enum int WM_EDGE_B = 8;

struct WmWindow
{
    bool used;
    bool hidden;
    bool minimized;
    bool maximized;     // filling the work area (see wmMaximize). restX.. is what to go back to
    int restX, restY;   // position of the drawable area and size before it was maximized
    int restW, restH;
    uint taskId;        // stable for this window, including when its surface is replaced
    uint surface;       // kernel surface id
    uint owner;         // task id of the program that owns it (see `ps` in the shell)
    int x, y;           // screen position of the top left corner of the drawable area
    uint flags;         // GFX_WIN_* (BORDERLESS, FIXED, BOTTOM, TOP, RESIZABLE), set by the client with GFX_EV_WM_HINTS
    ubyte opacity;      // whole-window opacity: 0 transparent, 255 opaque
    char[GFX_WM_TITLE_MAX + 1] title;
    char[GFX_WM_TITLE_BUF] titleNew;    // a title that is arriving in chunks (GFX_EV_WM_TITLE), not complete yet
    uint titleNext;                     // the number of the chunk that is expected next (0: a new title starts)
    Canvas canvas;      // the client's pixels, mapped into this program. Read only for us, by convention

    // Limits for the user resizing it (GFX_EV_WM_LIMITS), 0: none
    uint minW, minH, maxW, maxH;

    // A surface that is to replace `surface`, held back until it is committed for the first time.
    // Until then `surface` and `canvas` are what is shown; the client already uses `tail`.
    // `tail` is the newest surface the program has made for this window and we have not shown yet (0: none). It is
    // nextSurface, unless it was already gone when we heard of it (a program that resizes twice in a row: the
    // server only sees the first surface after it was replaced again). Then there is nothing to map, but the
    // window must not be lost: the next one in the chain names it as the one it replaces.
    uint tail;
    uint nextSurface;   // 0: none; otherwise equal to `tail`
    Canvas nextCanvas;
    bool surfaceGone;   // the kernel said that `surface` is gone, but we still show it until a replacement takes over

    // A GFX_EV_RESIZE that was sent and not answered yet (the answer is a swap of surfaces or a refusal)
    bool reqPending;
    int reqEdges;       // WM_EDGE_*: which edges of the window moved. The ones that are not L and T stay where they are
    int reqRight;       // screen position of the right and bottom edge of the drawable area when the drag
    int reqBottom;      // started: they stay there if the left/top edge is dragged
    bool reqPlace;      // the request is a maximize or restore: when the answer comes, the drawable area goes to
    int reqPosX, reqPosY;   // reqPosX, reqPosY and `maximized` becomes reqMaxState (reqEdges is not used then)
    bool reqMaxState;

    // The client asked for relative mouse mode (GFX_EV_WM_MOUSE_MODE). It only takes effect while the window has
    // the keyboard (and the screen is ours), see wmSyncMouseMode
    bool relMouse;

    // The client asked for key releases and modifier key presses (GFX_EV_WM_KEY_MODE). Others get presses only
    bool keyEvents;

    // What the user wants now, if it has not been sent yet (the client was still busy with the last request)
    bool wantValid;
    int wantW, wantH;
    int wantEdges, wantRight, wantBottom;
    bool wantPlace;     // same as reqPlace, for the wish
    int wantPosX, wantPosY;
    bool wantMaxState;
    int refusedW, refusedH;     // the size the client refused last (0: none): do not ask again
}

// All state is __gshared: user programs have no thread local storage.
__gshared WmWindow[WM_MAX_WINDOWS] wmWindows;
__gshared int[WM_MAX_WINDOWS] wmOrder;      // indices into wmWindows, back to front
__gshared int wmCount;                      // how many entries of wmOrder are valid
__gshared int wmFocus = -1;                 // window that gets the keyboard, -1: none
__gshared int wmGrab = -1;                  // window a mouse button press started on, until all buttons are up
__gshared bool wmGrabClient;                // ... and it was on the drawable area (so the client gets the events)
__gshared int wmDrag = -1;                  // window being moved by its title bar
__gshared int wmDragDx;                     // mouse position inside the window when the drag started
__gshared int wmDragDy;
__gshared int wmButtonArmed = -1;           // window whose title bar button is pressed (fires on release)
__gshared int wmButtonPart;                 // ... which one (WM_PART_CLOSE, _MINIMIZE or _MAXIMIZE)
__gshared int wmResize = -1;                // window being resized by the user
__gshared int wmResizeEdges;                // ... which edges (WM_EDGE_*)
__gshared int wmResizeMx;                   // ... mouse position, and the size and the right and bottom edge of its
__gshared int wmResizeMy;                   //     drawable area, when the drag started
__gshared int wmResizeW;
__gshared int wmResizeH;
__gshared int wmResizeRight;
__gshared int wmResizeBottom;
__gshared bool wmResizeSupported;           // does the kernel do surface replacement? (set from GFX_INFO_RESIZE; without it no resizing)
__gshared int wmCascade;                    // where the next window goes
__gshared uint wmNextTaskId = 1;
__gshared int wmMouseX;
__gshared int wmMouseY;
__gshared int wmMouseOver = -1;             // client window whose drawable area is under the pointer
__gshared int wmRelWindow = -1;             // window that gets GFX_EV_MOUSE_REL (relative mouse mode is in effect), -1: none
__gshared bool wmRelAttempt;                // did we switch the kernel to relative mode? (the kernel drops it by itself, see wmRelMouseKernelReset)
__gshared uint wmButtons;
__gshared int wmScreenW;
__gshared int wmScreenH;
__gshared bool wmSnapEnabled = WM_SNAP_DEFAULT;     // window snapping on/off; wmInit() resets it to WM_SNAP_DEFAULT

// Pending damage in screen coordinates (bounding box, half open); see wmTakeDamage()
__gshared bool wmHasDamage;
__gshared int wmDx0;
__gshared int wmDy0;
__gshared int wmDx1;
__gshared int wmDy1;

void wmInit(int screenW, int screenH)
{
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
        wmWindows[i].used = false;
    wmCount = 0;
    wmFocus = -1;
    wmGrab = -1;
    wmDrag = -1;
    wmButtonArmed = -1;
    wmResize = -1;
    wmCascade = 0;
    wmNextTaskId = 1;
    wmMouseOver = -1;
    wmRelWindow = -1;
    wmRelAttempt = false;
    wmScreenW = screenW;
    wmScreenH = screenH;
    wmSnapEnabled = WM_SNAP_DEFAULT;
    wmHasDamage = false;
}

pragma(inline, true)
T clamp(T)(T v, T mi, T ma) @nogc nothrow pure
{
    if (v < mi) return mi;
    if (v > ma) return ma;
    return v;
}

// Called when the display size changes
bool wmScreenResize(int screenW, int screenH)
{
    if (screenW == wmScreenW && screenH == wmScreenH)
        return false;
    int oldW = wmScreenW;
    int oldH = wmScreenH;
    int dW = screenW - oldW;
    int dH = screenH - oldH;
    wmScreenW = screenW;
    wmScreenH = screenH;

    wmDrag = -1;
    wmResize = -1;
    wmButtonArmed = -1;
    wmMouseX = clamp(wmMouseX, 0, wmScreenW - 1);
    wmMouseY = clamp(wmMouseY, 0, wmScreenH - 1);

    enum uint LAYERED = GFX_WIN_TOP | GFX_WIN_BOTTOM | GFX_WIN_FIXED;
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
    {
        WmWindow* w = &wmWindows[i];
        if (!w.used)
            continue;

        if (w.maximized)
        {
            // handled below, once the panels are known
        }
        else if ((w.flags & LAYERED) != 0)
        {
            // Stay glued to the edge that was touched, but only if the opposite edge was not touched too:
            // a full-width taskbar (x == 0) or a full-screen wallpaper (y == 0) must not move.
            if (w.y > 0 && w.y + w.canvas.height >= oldH)
                w.y += dH;
            if (w.x > 0 && w.x + w.canvas.width >= oldW)
                w.x += dW;
        }
        else
        {
            if (wmDecorated(w))
            {
                int nx = w.x;
                int ny = w.y;
                wmClampPosition(w, &nx, &ny);
                w.x = nx;
                w.y = ny;
            }
            wmShrinkToScreen(i);
        }

        GfxEvent e;
        e.type = GFX_EV_WM_SCREEN;
        e.a = screenW;
        e.b = screenH;
        ugfxSend(wmTarget(w), &e);      // queue full / program gone: nothing to do about it
    }

    wmRefitMaximized();
    wmAddDamage(0, 0, wmScreenW, wmScreenH);
    return true;
}

/// A window that is bigger than the screen can show asks its client for a smaller size.
private void wmShrinkToScreen(int idx)
{
    WmWindow* w = &wmWindows[idx];
    int nw = w.canvas.width;
    int nh = w.canvas.height;
    wmClampSize(w, &nw, &nh);
    if (nw > w.canvas.width) nw = w.canvas.width;       // only ever smaller here
    if (nh > w.canvas.height) nh = w.canvas.height;
    if (nw == w.canvas.width && nh == w.canvas.height)
        return;
    w.refusedW = 0;
    w.refusedH = 0;
    wmWantSize(idx, nw, nh, 0, 0, 0);
}

/// Maximized windows fill the work area again (same request as wmMaximize, for windows that already are).
/// Call it after a screen change AND whenever a panel has swapped its surface (end of wmSwapSurface, when
/// the window has GFX_WIN_TOP | GFX_WIN_BORDERLESS | GFX_WIN_NOFOCUS): until the panel has its new size,
/// wmWorkArea() does not see it as "across the whole screen" and the maximized window would cover it.
void wmRefitMaximized()
{
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
    {
        WmWindow* w = &wmWindows[i];
        if (!w.used || !w.maximized)
            continue;
        int x0, y0, x1, y1;
        wmWorkArea(&x0, &y0, &x1, &y1);
        int nw = x1 - x0;
        int nh = (y1 - y0) - WM_TITLE_H;
        wmClampSize(w, &nw, &nh, true);
        w.refusedW = 0;
        w.refusedH = 0;
        // Even when the size is unchanged this moves the window (wmSendResizeRequest handles that case)
        wmWantSize(i, nw, nh, 0, 0, 0, true, x0, y0 + WM_TITLE_H, true);
    }
}

// geometry

/// Does the window have a frame (border, title bar, close button)? Borderless ones do not.
bool wmDecorated(const(WmWindow)* w) { return (w.flags & GFX_WIN_BORDERLESS) == 0; }
bool wmIsBottom(const(WmWindow)* w) { return (w.flags & GFX_WIN_BOTTOM) != 0; }
bool wmNoFocus(const(WmWindow)* w) { return (w.flags & GFX_WIN_NOFOCUS) != 0; }
bool wmHidden(const(WmWindow)* w) { return w.hidden; }

/// The stacking layer of a set of flags: 0 = BOTTOM, 1 = ordinary, 2 = TOP. wmOrder is sorted by layer.
int wmLayerOfFlags(uint flags)
{
    if ((flags & GFX_WIN_TOP) != 0)
        return 2;
    if ((flags & GFX_WIN_BOTTOM) != 0)
        return 0;
    return 1;
}
int wmLayer(const(WmWindow)* w) { return wmLayerOfFlags(w.flags); }
bool wmIsFixed(const(WmWindow)* w) { return (w.flags & GFX_WIN_FIXED) != 0; }

/// Can the user resize it? It needs the flag and a frame to grab (and a kernel that can do it).
bool wmResizable(const(WmWindow)* w)
{
    return wmResizeSupported && (w.flags & GFX_WIN_RESIZABLE) != 0 && wmDecorated(w);
}

// The frame: the area including decoration. Without decoration it is the drawable area.
// It includes the outline, which is the outermost line of it.
// A maximized window has no outline and no border: only the title bar is left of the frame, and the drawable area
// reaches the edges of the work area.
int wmOutlineW(const(WmWindow)* w) { return w.maximized ? 0 : WM_OUTLINE; }
int wmBorderW(const(WmWindow)* w) { return w.maximized ? 0 : WM_BORDER; }
int wmSideW(const(WmWindow)* w) { return wmOutlineW(w) + wmBorderW(w); } // outline and border together

int wmFrameX(const(WmWindow)* w) { return wmDecorated(w) ? w.x - wmSideW(w) : w.x; }
int wmFrameY(const(WmWindow)* w) { return wmDecorated(w) ? w.y - WM_TITLE_H - wmSideW(w) : w.y; }
int wmFrameW(const(WmWindow)* w) { return wmDecorated(w) ? w.canvas.width + 2 * wmSideW(w) : w.canvas.width; }
int wmFrameH(const(WmWindow)* w) { return wmDecorated(w) ? w.canvas.height + WM_TITLE_H + 2 * wmSideW(w) : w.canvas.height; }

/// Left edge of the close button: it ends at the right edge of the drawable area, with the border to its right
int wmCloseX(const(WmWindow)* w) { return w.x + w.canvas.width - WM_CLOSE_SIZE; }

/// Top edge of the close button. It is placed so that the frame colour above it (the border and
/// whatever is left over in the title bar) is as thick as the one below it, between the button and the window.
int wmCloseY(const(WmWindow)* w) { return w.y - WM_TITLE_H + (WM_TITLE_H - WM_CLOSE_SIZE - wmBorderW(w)) / 2; }

/// Can the user maximize it? It has to be resizable, and movable: maximizing moves it.
bool wmCanMaximize(const(WmWindow)* w)
{
    return wmResizable(w) && !wmIsFixed(w);
}

/// Does the window have a maximize (restore) button? A maximized window keeps it, so that it can always go back,
/// even if its program stopped asking for GFX_WIN_RESIZABLE in the meantime.
bool wmHasMaximizeButton(const(WmWindow)* w)
{
    return wmDecorated(w) && (w.maximized || wmCanMaximize(w));
}

/// Does the window have a minimize button? Only if a taskbar is there to bring it back, and the window has a
/// button on it (windows of the BOTTOM and TOP layers do not).
bool wmHasMinimizeButton(const(WmWindow)* w)
{
    return wmDecorated(w) && wmHasTaskButton(w) && wmDesktopWindow() >= 0;
}

/// Left edge of the maximize button: left of the close button. Same top edge as the close button.
int wmMaximizeX(const(WmWindow)* w) { return wmCloseX(w) - WM_BUTTON_GAP - WM_BUTTON_SIZE; }

/// Left edge of the leftmost title bar button: the title text has to end before it.
int wmButtonsLeft(const(WmWindow)* w)
{
    if (wmHasMinimizeButton(w))
        return wmMinimizeX(w);
    if (wmHasMaximizeButton(w))
        return wmMaximizeX(w);
    return wmCloseX(w);
}

/// Left edge of the minimize button: left of the maximize button, or of the close button if there is no such button.
int wmMinimizeX(const(WmWindow)* w)
{
    return (wmHasMaximizeButton(w) ? wmMaximizeX(w) : wmCloseX(w)) - WM_BUTTON_GAP - WM_BUTTON_SIZE;
}

/**
 * The edges (WM_EDGE_* mask) of window `w` that a screen position grabs, 0 if it is not on a resize
 * handle. The handle is a band around the frame, WM_GRIP_OUT pixels outside of it and the frame's
 * outline and border inside, so it never covers the drawable area or the close button. Within
 * WM_GRIP_CORNER of a corner it grabs both edges. A window that cannot be moved by the user
 * (GFX_WIN_FIXED) has no left and top handles: resizing from there would move it.
 */
int wmEdgesAt(const(WmWindow)* w, int px, int py)
{
    if (!wmResizable(w) || w.maximized)
        return 0;
    int fx = wmFrameX(w) - WM_GRIP_OUT;
    int fy = wmFrameY(w) - WM_GRIP_OUT;
    int fw = wmFrameW(w) + 2 * WM_GRIP_OUT;
    int fh = wmFrameH(w) + 2 * WM_GRIP_OUT;
    int dl = px - fx;                       // distances from the outer edges of the handle area
    int dt = py - fy;
    int dr = fx + fw - 1 - px;
    int db = fy + fh - 1 - py;
    if (dl < 0 || dt < 0 || dr < 0 || db < 0)
        return 0;

    int band = WM_GRIP_OUT + WM_OUTLINE + WM_BORDER;
    int e = 0;
    if (dl < band) e |= WM_EDGE_L;
    if (dr < band) e |= WM_EDGE_R;
    if (dt < band) e |= WM_EDGE_T;
    if (db < band) e |= WM_EDGE_B;
    if (e == 0)
        return 0;

    if ((e & (WM_EDGE_L | WM_EDGE_R)) != 0 && (e & (WM_EDGE_T | WM_EDGE_B)) == 0)
    {
        // on a side: near the top or the bottom it is a corner
        if (dt < WM_GRIP_CORNER) e |= WM_EDGE_T;
        else if (db < WM_GRIP_CORNER) e |= WM_EDGE_B;
    }
    else if ((e & (WM_EDGE_T | WM_EDGE_B)) != 0 && (e & (WM_EDGE_L | WM_EDGE_R)) == 0)
    {
        if (dl < WM_GRIP_CORNER) e |= WM_EDGE_L;
        else if (dr < WM_GRIP_CORNER) e |= WM_EDGE_R;
    }

    if (wmIsFixed(w))
        e &= WM_EDGE_R | WM_EDGE_B;
    return e;
}

/// The edges (WM_EDGE_*) that the mouse cursor is on or is dragging, for the cursor picture: while
/// resizing the ones being dragged, not while another drag or a click that belongs to a window is going on.
int wmCursorEdges()
{
    if (wmResize >= 0)
        return wmResizeEdges;
    if (wmGrab >= 0)
        return 0;
    int hit = wmWindowAt(wmMouseX, wmMouseY);
    return (hit >= 0) ? wmEdgesAt(&wmWindows[hit], wmMouseX, wmMouseY) : 0;
}

/// The part of window `idx` at a screen position.
int wmHitPart(int idx, int px, int py)
{
    const(WmWindow)* w = &wmWindows[idx];
    if (wmHidden(w) || w.minimized)
        return WM_PART_NONE;
    if (px >= w.x && py >= w.y && px < w.x + w.canvas.width && py < w.y + w.canvas.height)
        return WM_PART_CLIENT;
    if (wmEdgesAt(w, px, py) != 0)
        return WM_PART_RESIZE;
    if (px < wmFrameX(w) || py < wmFrameY(w) || px >= wmFrameX(w) + wmFrameW(w) || py >= wmFrameY(w) + wmFrameH(w))
        return WM_PART_NONE;
    if (!wmDecorated(w))
        return WM_PART_NONE;                // the frame is the drawable area, which was tested above
    int cx = wmCloseX(w);
    int cy = wmCloseY(w);
    if (py >= cy && py < cy + WM_BUTTON_SIZE)
    {
        if (px >= cx && px < cx + WM_BUTTON_SIZE)
            return WM_PART_CLOSE;
        if (wmHasMaximizeButton(w))
        {
            int mx = wmMaximizeX(w);
            if (px >= mx && px < mx + WM_BUTTON_SIZE)
                return WM_PART_MAXIMIZE;
        }
        if (wmHasMinimizeButton(w))
        {
            int mx = wmMinimizeX(w);
            if (px >= mx && px < mx + WM_BUTTON_SIZE)
                return WM_PART_MINIMIZE;
        }
    }
    return WM_PART_TITLE;
}

/// The topmost window whose frame is under a screen position, -1 if there is none.
int wmWindowAt(int x, int y)
{
    for (int i = wmCount - 1; i >= 0; i--)
    {
        int idx = wmOrder[i];
        if (wmHitPart(idx, x, y) != WM_PART_NONE)
            return idx;
    }
    return -1;
}

// damage

/// Something changed on screen: x, y, w, h in screen coordinates (render.d clips them).
void wmAddDamage(int x, int y, int w, int h)
{
    if (w <= 0 || h <= 0)
        return;
    if (!wmHasDamage)
    {
        wmHasDamage = true;
        wmDx0 = x;
        wmDy0 = y;
        wmDx1 = x + w;
        wmDy1 = y + h;
        return;
    }
    if (x < wmDx0) wmDx0 = x;
    if (y < wmDy0) wmDy0 = y;
    if (x + w > wmDx1) wmDx1 = x + w;
    if (y + h > wmDy1) wmDy1 = y + h;
}

/// The frame of window `idx` (decoration included) has to be redrawn.
void wmDamageFrame(int idx)
{
    const(WmWindow)* w = &wmWindows[idx];
    if (wmHidden(w) || w.minimized)
        return;
    wmAddDamage(wmFrameX(w), wmFrameY(w), wmFrameW(w), wmFrameH(w));
}

/// Every visible window's frame has to be redrawn (what the title bars show depends on something outside the window).
private void wmDamageAllFrames()
{
    for (int i = 0; i < wmCount; i++)
        wmDamageFrame(wmOrder[i]);
}

/// Hands over (and forgets) what changed since the last call. False if nothing did.
bool wmTakeDamage(int* x, int* y, int* w, int* h)
{
    if (!wmHasDamage)
        return false;
    wmHasDamage = false;
    *x = wmDx0;
    *y = wmDy0;
    *w = wmDx1 - wmDx0;
    *h = wmDy1 - wmDy0;
    return true;
}

// windows

/// Index of the window of a kernel surface, -1 if we do not have one. Only the surface that is shown counts.
int wmFind(uint surface)
{
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
        if (wmWindows[i].used && wmWindows[i].surface == surface)
            return i;
    return -1;
}

/// Index of the window that has this surface as the one waiting to replace its own, -1 if none.
int wmFindNext(uint surface)
{
    if (surface == 0)
        return -1;
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
        if (wmWindows[i].used && wmWindows[i].nextSurface == surface)
            return i;
    return -1;
}

/// The window whose newest surface (see WmWindow.tail) this is, -1 if none.
int wmFindTail(uint surface)
{
    if (surface == 0)
        return -1;
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
        if (wmWindows[i].used && wmWindows[i].tail == surface)
            return i;
    return -1;
}

/// The window that a program means when it says its surface `surface` is replaced: the one it shows
/// or the newest one in the chain that we have not shown yet.
int wmFindChain(uint surface)
{
    if (surface == 0)
        return -1;
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
        if (wmWindows[i].used && (wmWindows[i].surface == surface || wmWindows[i].tail == surface))
            return i;
    return -1;
}

/// The window of a surface, shown or waiting. What a client sends us is about the surface it uses now,
/// which may be the one that is not shown yet.
int wmFindAny(uint surface)
{
    int idx = wmFind(surface);
    return (idx >= 0) ? idx : wmFindNext(surface);
}

/// The surface that the client of window `w` knows as its window: events for it are sent there.
uint wmTarget(const(WmWindow)* w)
{
    return (w.tail != 0) ? w.tail : w.surface;
}

private void wmSendFocus(int idx, int gained)
{
    GfxEvent e;
    e.type = GFX_EV_FOCUS;
    e.a = gained;
    ugfxSend(wmTarget(&wmWindows[idx]), &e);
}

private void wmSendClose(int idx)
{
    GfxEvent e;
    e.type = GFX_EV_CLOSE;
    ugfxSend(wmTarget(&wmWindows[idx]), &e);
}

private void wmSendMouseLeave(int idx)
{
    GfxEvent e;
    e.type = GFX_EV_MOUSE_LEAVE;
    if (ugfxSend(wmTarget(&wmWindows[idx]), &e) != 0)
        uprintf("gfxd: could not notify a client that the pointer left its window\n");
}

private bool wmHasTaskButton(const(WmWindow)* w)
{
    return w.used && !wmHidden(w) && wmLayer(w) == 1;
}

private int wmDesktopWindow()
{
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
        if (wmWindows[i].used && !wmHidden(&wmWindows[i]) &&
            (wmWindows[i].flags & GFX_WIN_DESKTOP) == GFX_WIN_DESKTOP)
            return i;
    return -1;
}

private void wmNotifyTaskbar(uint taskId, uint owner, int state, bool present)
{
    int desktop = wmDesktopWindow();
    if (desktop < 0)
        return;

    GfxEvent e;
    e.type = GFX_EV_WM_TASK_STATE;
    e.a = cast(int)taskId;
    e.b = cast(int)owner;
    e.c = state;
    e.d = present ? 1 : 0;
    if (ugfxSend(wmTarget(&wmWindows[desktop]), &e) != 0)
        uprintf("gfxd: could not notify the desktop taskbar\n");
}

private void wmNotifyTaskbar(int idx)
{
    WmWindow* w = &wmWindows[idx];
    if (wmHasTaskButton(w))
    {
        int state = 0;
        if (w.minimized)
            state |= GFX_TASK_MINIMIZED;
        if (idx == wmFocus)
            state |= GFX_TASK_FOCUSED;
        wmNotifyTaskbar(w.taskId, w.owner, state, true);
    }
}

/// Tells the taskbar the title of window `idx`: in chunks of GFX_WM_TASK_TITLE_CHUNK bytes (see "Window titles" in
/// ulib.gfx.proto). The desktop takes it when the last one has arrived.
private void wmNotifyTaskbarTitle(int idx)
{
    WmWindow* w = &wmWindows[idx];
    if (!wmHasTaskButton(w))
        return;
    int desktop = wmDesktopWindow();
    if (desktop < 0)
        return;

    uint length = 0;
    while (length < GFX_WM_TITLE_MAX && w.title[length] != 0)
        length++;
    uint chunks = (length + GFX_WM_TASK_TITLE_CHUNK - 1) / GFX_WM_TASK_TITLE_CHUNK;
    if (chunks == 0)
        chunks = 1;

    for (uint k = 0; k < chunks; k++)
    {
        uint[3] words;
        for (uint i = 0; i < GFX_WM_TASK_TITLE_CHUNK; i++)
        {
            uint pos = k * GFX_WM_TASK_TITLE_CHUNK + i;
            if (pos < length)
                words[i / 4] |= cast(uint)(cast(ubyte)w.title[pos]) << ((i % 4) * 8);
        }

        GfxEvent e;
        e.type = GFX_EV_WM_TASK_TITLE;
        e.a = cast(int)w.taskId;
        e.b = cast(int)words[0];
        e.c = cast(int)words[1];
        e.d = cast(int)words[2];
        e.reserved = k | (k + 1 == chunks ? GFX_TITLE_LAST : 0);
        if (ugfxSend(wmTarget(&wmWindows[desktop]), &e) != 0)
        {
            uprintf("gfxd: could not send a window title to the desktop taskbar\n");
            return;                         // the rest would not make a title
        }
    }
}

private void wmNotifyTaskbarSnapshot()
{
    int desktop = wmDesktopWindow();
    if (desktop < 0)
        return;

    GfxEvent reset;
    reset.type = GFX_EV_WM_TASK_RESET;
    if (ugfxSend(wmTarget(&wmWindows[desktop]), &reset) != 0)
    {
        uprintf("gfxd: could not reset the desktop taskbar\n");
        return;
    }
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
    {
        wmNotifyTaskbar(i);
        wmNotifyTaskbarTitle(i);
    }
}

/// A chunk of a client's title (GFX_EV_WM_TITLE, see "Window titles" in ulib.gfx.proto). The chunks are put together;
/// with the last one the window has the new title, and the taskbar is told if it is not the one it had.
void wmSetTitle(uint surface, const(GfxEvent)* ev)
{
    int idx = wmFindAny(surface);
    if (idx < 0)
        return;
    WmWindow* w = &wmWindows[idx];

    uint chunk = ev.reserved & GFX_TITLE_INDEX_MASK;
    bool last = (ev.reserved & GFX_TITLE_LAST) != 0;
    if (chunk == 0)
    {
        w.titleNew[] = 0;                   // a new title starts
        w.titleNext = 0;
    }
    if (chunk != w.titleNext || (chunk + 1) * GFX_WM_TITLE_CHUNK > w.titleNew.length)
    {
        w.titleNext = 0;                    // a chunk got lost or the title is too long: what we have is useless
        return;
    }

    uint[4] words;
    words[0] = cast(uint)ev.a;
    words[1] = cast(uint)ev.b;
    words[2] = cast(uint)ev.c;
    words[3] = cast(uint)ev.d;
    for (uint i = 0; i < GFX_WM_TITLE_CHUNK; i++)
        w.titleNew[chunk * GFX_WM_TITLE_CHUNK + i] = cast(char)((words[i / 4] >> ((i % 4) * 8)) & 0xFF);
    w.titleNext = chunk + 1;
    if (!last)
        return;
    w.titleNext = 0;

    // Complete: it ends at the first NUL, or at the longest title there can be
    char[GFX_WM_TITLE_MAX + 1] title;
    uint n = 0;
    while (n < GFX_WM_TITLE_MAX && w.titleNew[n] != 0)
    {
        title[n] = w.titleNew[n];
        n++;
    }
    while (n < title.length)
        title[n++] = 0;

    bool changed = false;
    for (uint i = 0; i < title.length; i++)
    {
        if (w.title[i] != title[i])
            changed = true;
        w.title[i] = title[i];
    }
    if (changed)
    {
        wmNotifyTaskbarTitle(idx);
        if (wmDecorated(w) && !w.minimized)
            wmDamageFrame(idx);             // the title bar shows it
    }
}

private int wmNextFocusable(int exclude)
{
    for (int i = wmCount - 1; i >= 0; i--)
    {
        int idx = wmOrder[i];
        if (idx != exclude && !wmHidden(&wmWindows[idx]) && !wmWindows[idx].minimized &&
            !wmNoFocus(&wmWindows[idx]))
            return idx;
    }
    return -1;
}

private int wmNextAboveBottom(int exclude)
{
    for (int i = wmCount - 1; i >= 0; i--)
    {
        int idx = wmOrder[i];
        if (idx != exclude && !wmHidden(&wmWindows[idx]) && !wmWindows[idx].minimized &&
            !wmIsBottom(&wmWindows[idx]) && !wmNoFocus(&wmWindows[idx]))
            return idx;
    }
    return -1;
}

private int wmFindTask(uint taskId)
{
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
        if (wmWindows[i].used && wmWindows[i].taskId == taskId)
            return i;
    return -1;
}

private void wmRemoveFromOrder(int idx)
{
    int j = 0;
    for (int i = 0; i < wmCount; i++)
        if (wmOrder[i] != idx)
            wmOrder[j++] = wmOrder[i];
    wmCount = j;
}

/// A taskbar click minimizes the focused window, or restores and focuses any other window.
void wmTaskbarAction(uint sourceSurface, uint taskId)
{
    int source = wmFind(sourceSurface);
    int desktop = wmDesktopWindow();
    int idx = wmFindTask(taskId);
    if (source < 0 || desktop < 0 || idx < 0 ||
        wmWindows[source].owner != wmWindows[desktop].owner ||
        !wmHasTaskButton(&wmWindows[idx]))
        return;

    WmWindow* w = &wmWindows[idx];
    if (w.minimized)
    {
        w.minimized = false;
        wmRestack(idx);
        wmDamageFrame(idx);
        wmSetFocus(idx);
        return;
    }

    if (wmFocus != idx)
    {
        wmRaise(idx);
        wmSetFocus(idx);
        return;
    }

    wmMinimize(idx);
}

/// Hides window `idx` until it is restored (wmTaskbarAction). Whatever the mouse was doing with it stops,
/// and the keyboard goes to the next window.
void wmMinimize(int idx)
{
    WmWindow* w = &wmWindows[idx];
    if (w.minimized)
        return;
    wmDamageFrame(idx);
    w.minimized = true;
    wmRemoveFromOrder(idx);
    if (wmGrab == idx)
        wmGrab = -1;
    if (wmDrag == idx)
        wmDrag = -1;
    if (wmResize == idx)
        wmResize = -1;
    if (wmButtonArmed == idx)
        wmButtonArmed = -1;
    if (wmMouseOver == idx)
        wmMouseOver = -1;
    wmSetFocus(wmNextFocusable(-1));
}

/// Gives the keyboard to window `idx` (-1: nobody). The windows are told, the frames redrawn.
void wmSetFocus(int idx)
{
    if (idx >= 0 && (wmHidden(&wmWindows[idx]) || wmWindows[idx].minimized || wmNoFocus(&wmWindows[idx])))
        idx = -1;
    if (idx == wmFocus)
        return;
    int old = wmFocus;
    if (wmFocus >= 0)
    {
        wmSendFocus(wmFocus, 0);
        wmDamageFrame(wmFocus);
    }
    wmFocus = idx;
    if (idx >= 0)
    {
        wmSendFocus(idx, 1);
        wmDamageFrame(idx);
    }
    if (old >= 0)
        wmNotifyTaskbar(old);
    if (idx >= 0)
        wmNotifyTaskbar(idx);
}

/// Puts window `idx` at the front of its layer: wmOrder is sorted by layer (BOTTOM, ordinary, TOP),
/// so it goes in front of every window of its own layer and of the ones below, but not of a higher one.
/// `idx` may or may not be in wmOrder already. Does not report damage.
private void wmRestack(int idx)
{
    int j = 0;
    for (int i = 0; i < wmCount; i++)
        if (wmOrder[i] != idx)
            wmOrder[j++] = wmOrder[i];
    wmCount = j;

    int layer = wmLayer(&wmWindows[idx]);
    int pos = 0;
    while (pos < wmCount && wmLayer(&wmWindows[wmOrder[pos]]) <= layer)
        pos++;
    for (int i = wmCount; i > pos; i--)
        wmOrder[i] = wmOrder[i - 1];
    wmOrder[pos] = idx;
    wmCount++;
}

/// Moves window `idx` in front of all others of its layer (see wmRestack).
void wmRaise(int idx)
{
    if (wmHidden(&wmWindows[idx]) || wmWindows[idx].minimized)
        return;
    // Already in front? Then it is the last window that is not in a higher layer.
    int layer = wmLayer(&wmWindows[idx]);
    int last = -1;
    for (int i = 0; i < wmCount && wmLayer(&wmWindows[wmOrder[i]]) <= layer; i++)
        last = i;
    if (last >= 0 && wmOrder[last] == idx)
        return;
    wmRestack(idx);
    wmDamageFrame(idx);
}

/// Limits a position of a decorated window so that part of its title bar stays on screen.
void wmClampPosition(const(WmWindow)* w, int* nx, int* ny)
{
    int minY = WM_TITLE_H + wmSideW(w);                 // the outline stays on screen, too
    if (*ny < minY)
        *ny = minY;
    if (*ny > wmScreenH - WM_TITLE_H)
        *ny = wmScreenH - WM_TITLE_H;
    int keep = 3 * WM_TITLE_H;
    if (*nx < keep - w.canvas.width)
        *nx = keep - w.canvas.width;
    if (*nx > wmScreenW - keep)
        *nx = wmScreenW - keep;
}

/// Moves window `idx` so that its drawable area starts at nx, ny. Keeps part of the title bar on screen.
void wmMoveWindow(int idx, int nx, int ny)
{
    WmWindow* w = &wmWindows[idx];
    wmClampPosition(w, &nx, &ny);
    if (nx == w.x && ny == w.y)
        return;
    wmDamageFrame(idx);                     // where it was
    w.x = nx;
    w.y = ny;
    wmDamageFrame(idx);                     // where it is now
}

/// If `edge` is within WM_SNAP_DIST of `target` and closer than what was found so far, remember the
/// shift that brings it there.
private void wmSnapTry(int edge, int target, int* shift, int* bestDist)
{
    int d = target - edge;
    int a = (d < 0) ? -d : d;
    if (a <= WM_SNAP_DIST && a < *bestDist)
    {
        *bestDist = a;
        *shift = d;
    }
}

/**
 * Window snapping: adjusts a wanted position (drawable area, nx, ny) of window `idx` so that the
 * edges of its frame line up with the screen edges and with the frames of the other windows when
 * they are within WM_SNAP_DIST. Per axis, the closest edge wins. Windows only snap to each other
 * if they are next to or across from one another (their extent on the other axis overlaps or is
 * within WM_SNAP_DIST), so a window does not jump to a neighbour on the other side of the screen.
 * Both "touching" (my right edge to your left edge) and "aligned" (left edge to left edge) count.
 */
private void wmSnapPosition(int idx, int* nx, int* ny)
{
    const(WmWindow)* w = &wmWindows[idx];
    int l = *nx - (w.x - wmFrameX(w));
    int t = *ny - (w.y - wmFrameY(w));
    int r = l + wmFrameW(w);
    int b = t + wmFrameH(w);

    int dx = 0;
    int dy = 0;
    int bestX = WM_SNAP_DIST + 1;
    int bestY = WM_SNAP_DIST + 1;

    wmSnapTry(l, 0, &dx, &bestX);
    wmSnapTry(r, wmScreenW, &dx, &bestX);
    wmSnapTry(t, 0, &dy, &bestY);
    wmSnapTry(b, wmScreenH, &dy, &bestY);

    for (int i = 0; i < wmCount; i++)
    {
        int o = wmOrder[i];
        if (o == idx)
            continue;
        const(WmWindow)* ow = &wmWindows[o];
        if (wmHidden(ow) || ow.minimized)
            continue;
        int ol = wmFrameX(ow);
        int ot = wmFrameY(ow);
        int or_ = ol + wmFrameW(ow);
        int ob = ot + wmFrameH(ow);

        if (t < ob + WM_SNAP_DIST && b > ot - WM_SNAP_DIST)     // level with it: snap horizontally
        {
            wmSnapTry(l, or_, &dx, &bestX);
            wmSnapTry(r, ol, &dx, &bestX);
            wmSnapTry(l, ol, &dx, &bestX);
            wmSnapTry(r, or_, &dx, &bestX);
        }
        if (l < or_ + WM_SNAP_DIST && r > ol - WM_SNAP_DIST)    // above or below it: snap vertically
        {
            wmSnapTry(t, ob, &dy, &bestY);
            wmSnapTry(b, ot, &dy, &bestY);
            wmSnapTry(t, ot, &dy, &bestY);
            wmSnapTry(b, ob, &dy, &bestY);
        }
    }
    *nx += dx;
    *ny += dy;
}

/// Moves window `idx` for a title bar drag to the wanted position, snapping it if that is switched on.
/// The wanted position always comes straight from the mouse, so a snapped window lets go as soon as
/// the mouse is more than WM_SNAP_DIST away.
private void wmDragWindow(int idx, int nx, int ny)
{
    if (wmSnapEnabled)
    {
        wmClampPosition(&wmWindows[idx], &nx, &ny);     // snap what will really be shown
        wmSnapPosition(idx, &nx, &ny);
    }
    wmMoveWindow(idx, nx, ny);                          // clamps again
}

/// A program created a surface (GFX_EV_SURFACE_NEW): map it and give it a window.
/// Returns the window index, or -1 (too many windows, or the kernel refused to map it).
int wmAdd(uint surface, uint owner, bool initiallyHidden)
{
    int slot = -1;
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
    {
        if (!wmWindows[i].used)
        {
            slot = i;
            break;
        }
    }
    if (slot < 0)
        return -1;

    GfxSurfaceDesc d;
    d.id = surface;
    if (ugfxServerMap(&d) != 0)
        return -1;

    WmWindow* w = &wmWindows[slot];
    *w = WmWindow.init;                     // no leftovers of a window that used this slot before
    w.used = true;
    w.hidden = initiallyHidden;
    w.taskId = wmNextTaskId++;
    if (wmNextTaskId == 0)
        wmNextTaskId = 1;
    w.surface = surface;
    w.owner = owner;
    w.canvas.pixels = d.pixels;
    w.canvas.width = cast(int)d.width;
    w.canvas.height = cast(int)d.height;
    w.canvas.stride = cast(int)(d.stride / 4);
    w.flags = 0;                            // ordinary until the client sends GFX_EV_WM_HINTS
    w.opacity = 255;
    w.x = 40 + (wmCascade % 8) * 32;
    w.y = 60 + (wmCascade % 8) * 32;
    wmCascade++;

    wmRestack(slot);
    wmDamageFrame(slot);
    if (!w.hidden)
        wmSetFocus(slot);                   // new visible windows get the keyboard
    return slot;
}

/// Shows or hides a window without changing its surface, hints, or contents.
void wmSetVisibility(int idx, bool visible)
{
    WmWindow* w = &wmWindows[idx];
    if (w.hidden == !visible)
        return;

    bool wasTask = wmHasTaskButton(w);
    bool wasDesktop = (w.flags & GFX_WIN_DESKTOP) == GFX_WIN_DESKTOP;
    wmDamageFrame(idx);                     // remove the old frame before it becomes hidden
    w.hidden = !visible;

    if (w.hidden)
    {
        bool sentLeave = false;
        if (wmGrab == idx)
        {
            if (wmGrabClient)
            {
                wmSendMouseLeave(idx);
                sentLeave = true;
            }
            wmGrab = -1;
            wmGrabClient = false;
        }
        if (wmDrag == idx)
            wmDrag = -1;
        if (wmResize == idx)
            wmResize = -1;
        if (wmButtonArmed == idx)
            wmButtonArmed = -1;
        if (wmMouseOver == idx)
        {
            if (!sentLeave)
                wmSendMouseLeave(idx);
            wmMouseOver = -1;
        }
        if (wmFocus == idx)
            wmSetFocus(wmNextFocusable(idx));
    }
    else
    {
        wmDamageFrame(idx);
        if (!w.minimized && !wmNoFocus(w) && !wmIsBottom(w))
        {
            wmRaise(idx);
            wmSetFocus(idx);
        }
    }

    bool isTask = wmHasTaskButton(w);
    if (wasTask && !isTask)
        wmNotifyTaskbar(w.taskId, w.owner, 0, false);
    else if (isTask)
    {
        wmNotifyTaskbar(idx);
        wmNotifyTaskbarTitle(idx);
    }
    bool isDesktop = (w.flags & GFX_WIN_DESKTOP) == GFX_WIN_DESKTOP;
    if (isDesktop || wasDesktop)
    {
        if (isDesktop)
            wmNotifyTaskbarSnapshot();
        wmDamageAllFrames();
    }
}

/**
 * A client asked for special treatment (GFX_EV_WM_HINTS): `flags` are GFX_WIN_*, and with
 * GFX_WIN_POSITION the drawable area goes to x, y. Everything about the window that depends
 * on the flags (frame, layer, who may move it) is updated, and the old and new places redrawn.
 */
void wmSetHints(int idx, uint flags, int x, int y)
{
    WmWindow* w = &wmWindows[idx];
    bool wasTask = wmHasTaskButton(w);
    bool wasDesktop = (w.flags & GFX_WIN_DESKTOP) == GFX_WIN_DESKTOP;
    flags &= GFX_WIN_ALL;
    if ((flags & GFX_WIN_TOP) != 0)
        flags &= ~GFX_WIN_BOTTOM;           // both do not make sense: TOP wins

    wmDamageFrame(idx);                     // the frame as it was
    bool layerChanged = wmLayer(w) != wmLayerOfFlags(flags);
    w.flags = flags;

    if ((flags & GFX_WIN_POSITION) != 0)
    {
        if (wmDecorated(w))
            wmClampPosition(w, &x, &y);     // do not lose a title bar off screen. A shell window may go anywhere
        w.x = x;
        w.y = y;
    }

    // Nothing that was going on with the old frame may continue
    if (wmDrag == idx && (wmIsFixed(w) || !wmDecorated(w)))
        wmDrag = -1;
    if (wmButtonArmed == idx && !wmDecorated(w))
        wmButtonArmed = -1;
    if (!wmDecorated(w))
        w.maximized = false;                // no frame, no way to say that it is maximized
    if (wmResize == idx && !wmResizable(w))
        wmResize = -1;

    if (layerChanged && !w.minimized)
        wmRestack(idx);                     // otherwise it keeps its place among the windows

    // A shell window should not keep the keyboard it got as a new window if someone else can have it
    if (wmFocus == idx)
    {
        if (wmHidden(w) || wmNoFocus(w))
            wmSetFocus(wmNextFocusable(idx));
        else if (wmIsBottom(w))
        {
            int next = wmNextAboveBottom(idx);
            if (next >= 0)
                wmSetFocus(next);
        }
    }
    wmDamageFrame(idx);                     // the frame as it is now

    bool isTask = wmHasTaskButton(w);
    if (wasTask && !isTask)
        wmNotifyTaskbar(w.taskId, w.owner, 0, false);
    else if (isTask)
    {
        wmNotifyTaskbar(idx);
        wmNotifyTaskbarTitle(idx);
    }
    bool isDesktop = (w.flags & GFX_WIN_DESKTOP) == GFX_WIN_DESKTOP;
    if (isDesktop || wasDesktop)
    {
        if (isDesktop)
            wmNotifyTaskbarSnapshot();
        wmDamageAllFrames();                // minimize buttons appear when there is a taskbar
    }
}

/// Changes whole-window opacity and schedules the affected area for composition.
void wmSetOpacity(int idx, ubyte opacity)
{
    WmWindow* w = &wmWindows[idx];
    if (w.opacity == opacity)
        return;
    w.opacity = opacity;
    if (!w.minimized)
        wmDamageFrame(idx);
}

/// The window `idx` ceases to exist: it is forgotten, the place it leaves is redrawn, the keyboard goes to the next one.
/// Its surfaces are let go of (the kernel frees them, their owner is gone).
private void wmDestroy(int idx)
{
    WmWindow* w = &wmWindows[idx];
    uint taskId = w.taskId;
    uint owner = w.owner;
    bool hadTaskButton = wmHasTaskButton(w);
    bool wasDesktop = (w.flags & GFX_WIN_DESKTOP) == GFX_WIN_DESKTOP;
    uint surface = w.surface;
    uint next = w.nextSurface;

    wmDamageFrame(idx);                     // the place it leaves has to be redrawn

    // Forget the window BEFORE letting go of the memory: nothing may touch its pixels afterwards.
    w.used = false;
    w.canvas.pixels = null;
    w.nextCanvas.pixels = null;
    w.nextSurface = 0;
    w.tail = 0;

    int j = 0;
    for (int i = 0; i < wmCount; i++)
        if (wmOrder[i] != idx)
            wmOrder[j++] = wmOrder[i];
    wmCount = j;

    if (wmGrab == idx)
        wmGrab = -1;
    if (wmDrag == idx)
        wmDrag = -1;
    if (wmResize == idx)
        wmResize = -1;
    if (wmButtonArmed == idx)
        wmButtonArmed = -1;
    if (wmMouseOver == idx)
        wmMouseOver = -1;
    if (wmFocus == idx)
    {
        wmFocus = -1;                       // the window is gone, no FOCUS event for it
        wmSetFocus(wmNextFocusable(-1));
    }

    // The kernel keeps the memory until we say we are done with it
    ugfxServerUnmap(surface);
    if (next != 0)
        ugfxServerUnmap(next);
    if (hadTaskButton)
        wmNotifyTaskbar(taskId, owner, 0, false);
    if (wasDesktop)
        wmDamageAllFrames();                // the minimize buttons go away with the taskbar
}

/// The program that owned the surface is gone (GFX_EV_SURFACE_GONE).
void wmRemove(uint surface)
{
    int idx = wmFind(surface);
    if (idx >= 0)
    {
        WmWindow* w = &wmWindows[idx];
        if (w.tail != 0)
        {
            // The program made a new surface for this window and let go of this one, as it does when
            // it resizes. The window goes on, with what we have, until the new one takes over (it
            // is gone as well if the program died: see below).
            w.surfaceGone = true;
            return;
        }
        wmDestroy(idx);
        return;
    }

    idx = wmFindTail(surface);
    if (idx >= 0)
    {
        // The newest surface of the program is gone before it was ever shown
        WmWindow* w = &wmWindows[idx];
        w.tail = 0;
        if (w.nextSurface != 0)
        {
            w.nextSurface = 0;
            w.nextCanvas = Canvas.init;
            ugfxServerUnmap(surface);
        }
        if (w.surfaceGone)
            wmDestroy(idx);                 // the old one is gone, too: that was the whole program
        else
        {
            w.reqPending = false;           // it will not answer any more
            wmSendResizeRequest(idx);
        }
        return;
    }

    // Not a surface that we show: one we already let go of (replaced before we saw it), or never mapped
    ugfxServerUnmap(surface);
}

// resizing

private uint wmLimitOf(int v)
{
    if (v <= 0)
        return 0;
    if (v > cast(int)GFX_MAX_SIDE)
        return GFX_MAX_SIDE;
    return cast(uint)v;
}

/// The client has opinions about the size the user can give the window (GFX_EV_WM_LIMITS). 0: none.
void wmSetLimits(int idx, int minW, int minH, int maxW, int maxH)
{
    WmWindow* w = &wmWindows[idx];
    w.minW = wmLimitOf(minW);
    w.minH = wmLimitOf(minH);
    w.maxW = wmLimitOf(maxW);
    w.maxH = wmLimitOf(maxH);
}

/// Brings a wanted size of the drawable area of window `w` within what it can be: the client's limits, but never
/// smaller than WM_MIN_W x WM_MIN_H, never bigger than the screen can show (decoration included), and
/// not more than the kernel gives for one surface. If limits contradict each other, the minimum wins.
private void wmClampSize(const(WmWindow)* w, int* nw, int* nh, bool maximized = false)
{
    int minW = WM_MIN_W;
    int minH = WM_MIN_H;
    if (w.minW != 0 && cast(int)w.minW > minW)
        minW = cast(int)w.minW;
    if (w.minH != 0 && cast(int)w.minH > minH)
        minH = cast(int)w.minH;

    int side = maximized ? 0 : WM_BORDER + WM_OUTLINE;      // a maximized window has no border: it may be the whole screen wide
    int maxW = wmScreenW - 2 * side;
    int maxH = wmScreenH - WM_TITLE_H - 2 * side;
    if (maxW > cast(int)GFX_MAX_SIDE)
        maxW = cast(int)GFX_MAX_SIDE;
    if (maxH > cast(int)GFX_MAX_SIDE)
        maxH = cast(int)GFX_MAX_SIDE;
    if (w.maxW != 0 && cast(int)w.maxW < maxW)
        maxW = cast(int)w.maxW;
    if (w.maxH != 0 && cast(int)w.maxH < maxH)
        maxH = cast(int)w.maxH;
    if (maxW < minW)
        maxW = minW;
    if (maxH < minH)
        maxH = minH;

    int cw = *nw;
    int ch = *nh;
    if (cw < minW) cw = minW;
    if (cw > maxW) cw = maxW;
    if (ch < minH) ch = minH;
    if (ch > maxH) ch = maxH;

    // a surface can only have so many bytes
    if (cast(ulong)cw * cast(ulong)ch * 4 > GFX_MAX_SURFACE_BYTES)
    {
        int fit = cast(int)(GFX_MAX_SURFACE_BYTES / (cast(ulong)cw * 4));
        ch = (fit < minH) ? minH : fit;
    }
    *nw = cw;
    *nh = ch;
}

/// Sends the client what the user wants (wantW x wantH), if it is not busy with an earlier request and
/// if that is not the size it has already (or refused). The request is one at a time: the answer to it is
/// a surface swap (wmSwapSurface) or a refusal (wmResizeRefused), which both call this again.
private void wmSendResizeRequest(int idx)
{
    WmWindow* w = &wmWindows[idx];
    if (!w.wantValid || w.reqPending)
        return;
    w.wantValid = false;
    if (w.wantW == w.canvas.width && w.wantH == w.canvas.height)
    {
        // Nothing to ask for. A maximize or restore may still have to move the window
        if (w.wantPlace)
            wmPlace(idx, w.wantPosX, w.wantPosY, w.wantMaxState);
        return;
    }
    if (w.wantW == w.refusedW && w.wantH == w.refusedH)
        return;

    GfxEvent e;
    e.type = GFX_EV_RESIZE;
    e.a = w.wantW;
    e.b = w.wantH;
    if (ugfxSend(wmTarget(w), &e) != 0)
        return;                             // could not be delivered (queue full, program gone): nobody will answer
    w.reqPending = true;
    w.reqEdges = w.wantEdges;
    w.reqRight = w.wantRight;
    w.reqBottom = w.wantBottom;
    w.reqPlace = w.wantPlace;
    w.reqPosX = w.wantPosX;
    w.reqPosY = w.wantPosY;
    w.reqMaxState = w.wantMaxState;
}

/// Puts the drawable area of window `idx` at x, y (no clamping: this is for a maximized window and for going back to
/// where a window was) and records whether it is maximized. Reports the damage.
private void wmPlace(int idx, int x, int y, bool maximized)
{
    WmWindow* w = &wmWindows[idx];
    wmDamageFrame(idx);
    w.x = x;
    w.y = y;
    w.maximized = maximized;
    wmDamageFrame(idx);
}

/// The user wants window `idx` to be nw x nh (drawable area). `edges` are the ones being dragged, `right` and
/// `bottom` the screen position of the drawable area's right and bottom edge before the drag: they stay
/// there if the left or top edge is dragged.
private void wmWantSize(int idx, int nw, int nh, int edges, int right, int bottom,
                        bool place = false, int posX = 0, int posY = 0, bool maxState = false)
{
    WmWindow* w = &wmWindows[idx];
    w.wantValid = true;
    w.wantW = nw;
    w.wantH = nh;
    w.wantEdges = edges;
    w.wantRight = right;
    w.wantBottom = bottom;
    w.wantPlace = place;                    // a maximize or restore: the window goes to posX, posY when it has the size
    w.wantPosX = posX;
    w.wantPosY = posY;
    w.wantMaxState = maxState;
    wmSendResizeRequest(idx);               // does nothing while an earlier request is open: the wish is kept
}

/// The part of the screen that maximized windows fill: all of it, except what a panel (a borderless, fixed,
/// top layer, no focus window as wide as the screen: the taskbar) covers at the top or at the bottom.
private void wmWorkArea(int* x0, int* y0, int* x1, int* y1)
{
    *x0 = 0;
    *y0 = 0;
    *x1 = wmScreenW;
    *y1 = wmScreenH;
    enum uint PANEL = GFX_WIN_TOP | GFX_WIN_BORDERLESS | GFX_WIN_NOFOCUS;
    for (int i = 0; i < WM_MAX_WINDOWS; i++)
    {
        const(WmWindow)* p = &wmWindows[i];
        if (!p.used || wmHidden(p) || p.minimized || (p.flags & PANEL) != PANEL)
            continue;
        if (p.x > 0 || p.x + p.canvas.width < wmScreenW)
            continue;                       // not across the whole screen
        int top = p.y;
        int bottom = p.y + p.canvas.height;
        if (top <= 0)
        {
            if (bottom > *y0)
                *y0 = bottom;
        }
        else if (bottom >= wmScreenH)
        {
            if (top < *y1)
                *y1 = top;
        }
    }
}

/// Makes window `idx` fill the work area (see wmWorkArea), if the user may do that to it (wmCanMaximize). Like a
/// resize with the mouse it is a request to the program: the window changes when the program has answered, and
/// stays as it was if the program refuses. The size and place it had are kept for wmRestore.
void wmMaximize(int idx)
{
    WmWindow* w = &wmWindows[idx];
    if (w.minimized || w.maximized || !wmCanMaximize(w))
        return;

    int x0, y0, x1, y1;
    wmWorkArea(&x0, &y0, &x1, &y1);
    int nw = x1 - x0;                       // no border when maximized: only the title bar is above the drawable area
    int nh = (y1 - y0) - WM_TITLE_H;
    wmClampSize(w, &nw, &nh, true);         // the program's limits count, too

    w.restX = w.x;
    w.restY = w.y;
    w.restW = w.canvas.width;
    w.restH = w.canvas.height;
    w.refusedW = 0;                         // what was refused during some other drag may work now
    w.refusedH = 0;
    wmWantSize(idx, nw, nh, 0, 0, 0, true, x0, y0 + WM_TITLE_H, true);
}

/// Takes a maximized window back to the size and place it had.
void wmRestore(int idx)
{
    WmWindow* w = &wmWindows[idx];
    if (w.minimized || !w.maximized)
        return;

    int nw = w.restW;
    int nh = w.restH;
    wmClampSize(w, &nw, &nh);
    w.refusedW = 0;
    w.refusedH = 0;
    wmWantSize(idx, nw, nh, 0, 0, 0, true, w.restX, w.restY, false);
}

/// The user pressed the mouse on a resize handle of window `idx` (at the current mouse position).
private void wmBeginResize(int idx)
{
    WmWindow* w = &wmWindows[idx];
    wmResize = idx;
    w.maximized = false;                    // (no handles while it is maximized: this does not happen)
    wmResizeEdges = wmEdgesAt(w, wmMouseX, wmMouseY);
    wmResizeMx = wmMouseX;
    wmResizeMy = wmMouseY;
    wmResizeW = w.canvas.width;
    wmResizeH = w.canvas.height;
    wmResizeRight = w.x + w.canvas.width;
    wmResizeBottom = w.y + w.canvas.height;
    w.refusedW = 0;                         // a new drag: what was refused before may work now
    w.refusedH = 0;
}

/// The mouse moved while window `idx` is being resized. The size comes from where the drag started, not from
/// what the window is now, so a slow client does not make the window drift.
private void wmResizeMove(int idx, int mx, int my)
{
    WmWindow* w = &wmWindows[idx];
    int dx = mx - wmResizeMx;
    int dy = my - wmResizeMy;
    int nw = wmResizeW;
    int nh = wmResizeH;
    if ((wmResizeEdges & WM_EDGE_R) != 0)
        nw += dx;
    else if ((wmResizeEdges & WM_EDGE_L) != 0)
        nw -= dx;
    if ((wmResizeEdges & WM_EDGE_B) != 0)
        nh += dy;
    else if ((wmResizeEdges & WM_EDGE_T) != 0)
        nh -= dy;
    wmClampSize(w, &nw, &nh);

    if ((wmResizeEdges & WM_EDGE_T) != 0)
    {
        // the bottom edge stays: the title bar must not end up above the screen (see wmClampPosition)
        int room = wmResizeBottom - (WM_TITLE_H + WM_BORDER + WM_OUTLINE);
        if (nh > room && room >= WM_MIN_H)
            nh = room;
    }
    wmWantSize(idx, nw, nh, wmResizeEdges, wmResizeRight, wmResizeBottom);
}

/**
 * A program made a surface that replaces one of its own (GFX_EV_SURFACE_NEW with `d` != 0): it is the new
 * picture of that window. The surface is mapped and kept as `nextSurface`; the window keeps showing the old one
 * until the new one is committed for the first time (wmSurfaceCommitted), because it starts out black.
 * False if there is no window with the surface that is replaced: the caller makes a window of it then.
 *
 * The surface may be gone already (the program replaced it again right away, and we are only now getting to the
 * first NEW): it cannot be mapped then, but it is still a link in the chain, and the window stays.
 */
bool wmReplace(uint replaces, uint surface)
{
    int idx = wmFindChain(replaces);
    if (idx < 0)
        return false;

    WmWindow* w = &wmWindows[idx];
    if (w.nextSurface != 0)
    {
        ugfxServerUnmap(w.nextSurface);     // the program changed its mind again before we showed that one
        w.nextSurface = 0;
        w.nextCanvas = Canvas.init;
    }
    w.tail = surface;

    GfxSurfaceDesc d;
    d.id = surface;
    if (ugfxServerMap(&d) != 0)
        return true;                        // gone already: the next one in the chain takes its place

    w.nextSurface = surface;
    w.nextCanvas.pixels = d.pixels;
    w.nextCanvas.width = cast(int)d.width;
    w.nextCanvas.height = cast(int)d.height;
    w.nextCanvas.stride = cast(int)(d.stride / 4);
    return true;
}

/// Window `idx` shows its new surface from now on: same place (but see below), new size, old surface let go of.
private void wmSwapSurface(int idx)
{
    WmWindow* w = &wmWindows[idx];
    if (w.nextSurface == 0)
        return;

    wmDamageFrame(idx);                     // the frame as it was
    uint old = w.surface;
    w.surface = w.nextSurface;
    w.canvas = w.nextCanvas;                // from here on nothing looks at the old pixels
    w.nextSurface = 0;
    w.nextCanvas = Canvas.init;
    w.tail = 0;
    w.surfaceGone = false;

    // Resized with the mouse: the edges that were not dragged stay where they were, even if the program
    // made the window another size than it was asked for.
    if (w.reqPending)
    {
        if (w.reqPlace)
        {
            // Maximize or restore: it goes where it was meant to, whatever size the program made it
            w.x = w.reqPosX;
            w.y = w.reqPosY;
            w.maximized = w.reqMaxState;
        }
        else
        {
            if ((w.reqEdges & WM_EDGE_L) != 0)
                w.x = w.reqRight - w.canvas.width;
            if ((w.reqEdges & WM_EDGE_T) != 0)
                w.y = w.reqBottom - w.canvas.height;
        }
        w.reqPending = false;               // answered
        w.reqPlace = false;
    }
    if (wmDecorated(w))
    {
        int nx = w.x;
        int ny = w.y;
        wmClampPosition(w, &nx, &ny);
        w.x = nx;
        w.y = ny;
    }
    wmDamageFrame(idx);                     // the frame as it is now

    ugfxServerUnmap(old);
    wmSendResizeRequest(idx);               // the user may have dragged on in the meantime
}

/// A surface was committed (GFX_EV_SURFACE_DAMAGE). True if that was the first picture of a surface that was
/// waiting to replace a window's one: the window shows it now, and nothing else has to be done for it.
bool wmSurfaceCommitted(uint surface)
{
    int idx = wmFindNext(surface);
    if (idx < 0)
        return false;
    wmSwapSurface(idx);
    return true;
}

/// The client did not take a size that it was asked for (GFX_EV_WM_RESIZE_REFUSED): the window stays as it is
/// and the size is not asked for again during this drag.
void wmResizeRefused(uint surface, int width, int height)
{
    int idx = wmFindAny(surface);
    if (idx < 0)
        return;
    WmWindow* w = &wmWindows[idx];
    w.reqPending = false;
    w.reqPlace = false;                     // a maximize or restore that was refused does not happen
    w.refusedW = width;
    w.refusedH = height;
    wmSendResizeRequest(idx);               // a newer wish, if there is one
}

// input

/// A key press (GFX_EV_KEY). Goes to the window that has the keyboard.
void wmHandleKey(const(GfxEvent)* ev)
{
    if (wmFocus < 0)
        return;
    // Releases and the presses of modifier keys are new to programs that were written for presses only
    // (they would take a release for a second press): only windows that asked for them get them
    if ((ev.c & (GFX_MOD_RELEASE | GFX_MOD_MODKEY)) != 0 && !wmWindows[wmFocus].keyEvents)
        return;
    ugfxSend(wmTarget(&wmWindows[wmFocus]), ev);
}

/// A client asks for key releases (GFX_EV_WM_KEY_MODE) or gives them up.
void wmSetKeyEvents(uint surface, bool on)
{
    int idx = wmFindAny(surface);
    if (idx >= 0)
        wmWindows[idx].keyEvents = on;
}

/// The screen changed hands (GFX_EV_VISIBLE): releases that happened while it was not ours were never seen.
/// Tells the window that has the keyboard to forget the keys it thinks are held.
void wmKeysReset()
{
    if (wmFocus < 0 || !wmWindows[wmFocus].keyEvents)
        return;
    GfxEvent e;
    e.type = GFX_EV_WM_KEYS_RESET;
    ugfxSend(wmTarget(&wmWindows[wmFocus]), &e);
}

/// The mouse moved or a button changed (GFX_EV_MOUSE, screen coordinates).
void wmHandleMouse(const(GfxEvent)* ev)
{
    wmMouseX = ev.a;
    wmMouseY = ev.b;
    uint buttons = cast(uint)ev.c;
    uint pressed = buttons & ~wmButtons;
    wmButtons = buttons;

    // A window is being dragged: the mouse belongs to the window manager until the button is up
    if (wmDrag >= 0)
    {
        wmDragWindow(wmDrag, wmMouseX - wmDragDx, wmMouseY - wmDragDy);
        if (buttons == 0)
        {
            wmDrag = -1;
            wmGrab = -1;
        }
        return;
    }

    // A window is being resized: same, the mouse belongs to the window manager
    if (wmResize >= 0)
    {
        wmResizeMove(wmResize, wmMouseX, wmMouseY);
        if (buttons == 0)
        {
            wmResize = -1;
            wmGrab = -1;
        }
        return;
    }

    // A title bar button is pressed: it only counts if the mouse is released on it, too
    if (wmButtonArmed >= 0)
    {
        if (buttons == 0)
        {
            int armed = wmButtonArmed;
            wmButtonArmed = -1;
            wmGrab = -1;
            if (wmHitPart(armed, wmMouseX, wmMouseY) == wmButtonPart)
            {
                if (wmButtonPart == WM_PART_CLOSE)
                    wmSendClose(armed);
                else if (wmButtonPart == WM_PART_MINIMIZE)
                    wmMinimize(armed);
                else if (wmButtonPart == WM_PART_MAXIMIZE)
                {
                    if (wmWindows[armed].maximized)
                        wmRestore(armed);
                    else
                        wmMaximize(armed);
                }
            }
        }
        return;
    }

    int hit = wmWindowAt(wmMouseX, wmMouseY);
    int part = (hit >= 0) ? wmHitPart(hit, wmMouseX, wmMouseY) : WM_PART_NONE;
    int over = (part == WM_PART_CLIENT) ? hit : -1;
    if (over != wmMouseOver)
    {
        int previous = wmMouseOver;
        wmMouseOver = over;
        if (previous >= 0 && wmWindows[previous].used)
            wmSendMouseLeave(previous);
    }

    // A click brings the window to the front and gives it the keyboard. From then on, until
    // all buttons are up, the mouse belongs to that window (so dragging out of it works).
    if (pressed != 0 && wmGrab < 0)
    {
        if (hit >= 0)
        {
            wmRaise(hit);
            if (!wmNoFocus(&wmWindows[hit]))
                wmSetFocus(hit);
        }
        else
            wmSetFocus(-1);
        wmGrab = hit;
        wmGrabClient = (part == WM_PART_CLIENT);

        if ((pressed & GFX_BTN_LEFT) != 0)
        {
            if (part == WM_PART_TITLE && !wmIsFixed(&wmWindows[hit]) && !wmWindows[hit].maximized)
            {
                wmDrag = hit;
                wmDragDx = wmMouseX - wmWindows[hit].x;
                wmDragDy = wmMouseY - wmWindows[hit].y;
                return;
            }
            if (part == WM_PART_CLOSE || part == WM_PART_MINIMIZE || part == WM_PART_MAXIMIZE)
            {
                wmButtonArmed = hit;
                wmButtonPart = part;
                return;
            }
            if (part == WM_PART_RESIZE)
            {
                wmBeginResize(hit);
                return;
            }
        }
    }

    // Only the drawable area belongs to the client; the decoration is ours
    int target = -1;
    if (wmGrab >= 0)
    {
        if (wmGrabClient)
            target = wmGrab;
    }
    else if (part == WM_PART_CLIENT)
        target = hit;

    if (target >= 0)
    {
        GfxEvent fwd = *ev;
        fwd.a = wmMouseX - wmWindows[target].x;     // relative to the window's drawable area
        fwd.b = wmMouseY - wmWindows[target].y;
        ugfxSend(wmTarget(&wmWindows[target]), &fwd);
    }

    if (buttons == 0)
        wmGrab = -1;
}

/**
 * Relative mouse motion (GFX_EV_MOUSE_REL: a, b = dx, dy, c = buttons, d = wheel). The kernel only sends it while
 * we asked for relative mode, and we only ask for it for a window that wants it and has the keyboard.
 * The pointer does not exist then: no hit testing, no clicks on frames, no focus change. Everything goes to the
 * window as it is, and it is forwarded as GFX_EV_MOUSE_REL, not GFX_EV_MOUSE (the window sees motion, not positions).
 */
void wmHandleMouseRel(const(GfxEvent)* ev)
{
    uint buttons = cast(uint)ev.c;
    int idx = wmRelWindow;

    // Nobody to give it to: a leftover from before the mode ended, or the window went away since. Keep the button
    // state up to date, so that the next absolute event does not see buttons that were released meanwhile as new presses.
    if (idx < 0 || !wmWindows[idx].used || !wmWindows[idx].relMouse || idx != wmFocus)
    {
        wmButtons = buttons;
        return;
    }

    wmButtons = buttons;
    GfxEvent fwd = *ev;
    ugfxSend(wmTarget(&wmWindows[idx]), &fwd);      // queue full / program gone: nothing to do about it
}

/// A client asks for relative mouse mode (GFX_EV_WM_MOUSE_MODE) or gives it up. The window keeps the wish;
/// the mode itself is switched in wmSyncMouseMode, so it follows the keyboard focus.
void wmSetRelMouse(uint surface, bool on)
{
    int idx = wmFindAny(surface);
    if (idx >= 0)
        wmWindows[idx].relMouse = on;
}

/// Is relative mouse mode in effect (the cursor is not shown)?
bool wmRelMouseActive()
{
    return wmRelWindow >= 0;
}

/// The kernel left relative mode by itself (the screen went back to the shell: GFX_EV_VISIBLE): forget that we
/// asked for it. The wish stays with the window, so it is asked for again when the screen is ours again.
void wmRelMouseKernelReset()
{
    wmRelAttempt = false;
    wmRelWindow = -1;
}

/**
 * Brings the kernel's mouse mode in line with the window manager: relative while the window that has the keyboard
 * wants it (and is shown, and we have the screen), absolute otherwise. Call once per round of events, after they
 * are handled; it is cheap and only makes a system call when the wanted mode changes.
 */
void wmSyncMouseMode(bool screenVisible)
{
    int want = -1;
    if (screenVisible && wmFocus >= 0)
    {
        WmWindow* f = &wmWindows[wmFocus];
        if (f.used && f.relMouse && !wmHidden(f) && !f.minimized)
            want = wmFocus;
    }

    bool wantOn = want >= 0;
    if (wantOn != wmRelAttempt)
    {
        if (wantOn)
        {
            // The mouse stops being a pointer: whatever it was in the middle of (moving or resizing a window,
            // a pressed title bar button) is over
            wmGrab = -1;
            wmDrag = -1;
            wmResize = -1;
            wmButtonArmed = -1;
        }
        int previous = ugfxServerSetMouseMode(wantOn ? 1 : 0);
        wmRelAttempt = wantOn;      // also when it failed: do not ask again every round
        if (wantOn && previous < 0)
        {
            uprintf("gfxd: the kernel refused relative mouse mode\n");
            want = -1;
        }
    }
    wmRelWindow = want;
}
