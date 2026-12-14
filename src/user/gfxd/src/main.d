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

module main;

/**
 * GFXD - the graphics server.
 *
 * Everything it does is a reaction to events from ugfxPoll():
 *   GFX_EV_SURFACE_NEW / _DAMAGE / _GONE   programs and their drawable areas   -> wm.d
 *                                           (a NEW with `d` != 0 is a program resizing its window)
 *   GFX_EV_WM_HINTS / _LIMITS / _RESIZE_REFUSED   a program asks for special treatment of its window,
 *                                           for limits to its size, or says no to a resize request -> wm.d
 *   GFX_EV_VISIBLE                          the screen was given / taken away
 *   GFX_EV_KEY / GFX_EV_MOUSE               input, only while we have the screen -> wm.d
 * and then, when something changed, a new picture is composed (render.d) and presented.
 */

import ulib.sys.dios;
import ulib.gfx;
import wm;
import render;

enum ulong FRAME_MS = 16; // at most ~60 pictures per second

__gshared bool running = true;
__gshared bool sceneDirty = true; // the whole screen is out of date (start, screen regained)
__gshared bool cursorDirty; // only the mouse moved: cheap update
__gshared bool cursorVisible = true;

void handleEvent(const(GfxEvent)* ev)
{
    switch (ev.type)
    {
        case GFX_EV_SURFACE_NEW:
            // ev.d: the surface of the same program that this one replaces (it was resized), 0 for a new window
            if (ev.d == 0 || !wmReplace(cast(uint)ev.d, ev.surface))
                wmAdd(ev.surface, cast(uint)ev.c,
                    (ev.reserved & GFX_SURFACE_CREATE_HIDDEN) != 0);
            break;

        case GFX_EV_SURFACE_DAMAGE:
            // ev.a, ev.b, ev.c, ev.d: the rectangle that changed, relative to the surface.
        {
            int idx = wmFind(ev.surface);
            if (idx >= 0)
                renderAddDamage(wmWindows[idx].x + ev.a, wmWindows[idx].y + ev.b, ev.c, ev.d);
            else
                wmSurfaceCommitted(ev.surface);     // the first picture of a resized window: it is shown now
            break;
        }

        case GFX_EV_SURFACE_GONE:
            wmRemove(ev.surface);
            break;

        case GFX_EV_WM_HINTS:
            // From a client: ev.a = GFX_WIN_* flags, ev.b, ev.c = position (with GFX_WIN_POSITION)
        {
            int idx = wmFindAny(ev.surface);
            if (idx >= 0)
                wmSetHints(idx, cast(uint)ev.a, ev.b, ev.c);
            break;
        }

        case GFX_EV_WM_VISIBILITY:
            // From a client: ev.a = 1 shown, 0 hidden
        {
            int idx = wmFindAny(ev.surface);
            if (idx >= 0)
            {
                if (ev.a == 0 || ev.a == 1)
                    wmSetVisibility(idx, ev.a != 0);
                else
                    uprintf("gfxd: invalid window visibility\n");
            }
            break;
        }

        case GFX_EV_WM_MOUSE_MODE:
            // From a client: ev.a = 0 absolute (the pointer), 1 relative (mouse look, GFX_EV_MOUSE_REL)
            if (ev.a == 0 || ev.a == 1)
                wmSetRelMouse(ev.surface, ev.a != 0);
            else
                uprintf("gfxd: invalid mouse mode\n");
            break;

        case GFX_EV_WM_KEY_MODE:
            // From a client: ev.a = 1 also send key releases and modifier key presses, 0 presses only
            if (ev.a == 0 || ev.a == 1)
                wmSetKeyEvents(ev.surface, ev.a != 0);
            else
                uprintf("gfxd: invalid key mode\n");
            break;

        case GFX_EV_WM_OPACITY:
            // From a client: ev.a = whole-window opacity, 0 transparent .. 255 opaque
        {
            int idx = wmFindAny(ev.surface);
            if (idx >= 0)
            {
                if (ev.a < 0 || ev.a > 255)
                    uprintf("gfxd: invalid window opacity\n");
                else
                    wmSetOpacity(idx, cast(ubyte)ev.a);
            }
            break;
        }

        case GFX_EV_WM_LIMITS:
            // From a client: ev.a, ev.b = smallest width, height, ev.c, ev.d = largest (0: none)
        {
            int idx = wmFindAny(ev.surface);
            if (idx >= 0)
                wmSetLimits(idx, ev.a, ev.b, ev.c, ev.d);
            break;
        }

        case GFX_EV_WM_RESIZE_REFUSED:
            // From a client: ev.a, ev.b = the size that it did not take
            wmResizeRefused(ev.surface, ev.a, ev.b);
            break;

        case GFX_EV_WM_TASK_ACTION:
            // From the desktop: ev.a is the stable taskbar window id.
            wmTaskbarAction(ev.surface, cast(uint)ev.a);
            break;

        case GFX_EV_WM_TITLE:
            wmSetTitle(ev.surface, ev);
            break;

        case GFX_EV_VISIBLE:
            renderVisible = ev.a != 0;
            wmRelMouseKernelReset(); // the kernel goes back to the pointer when the screen changes hands
            wmKeysReset(); // and keys may have been let go while the screen was not ours
            sceneDirty = true; // when we get the screen back it must be repainted fully
            break;

        case GFX_EV_SCREEN:
            GfxInfo info;
            if (ugfxInfo(&info) != 0) // this call is also the kernel's acknowledgement
                break;
            if (cast(int)info.width == renderScreen.width && cast(int)info.height == renderScreen.height)
                break;
            if (!renderResize(info.width, info.height))
            {
                // Both old buffers are intact but no longer match the screen, and a present with
                // pitch 0 would read them with the wrong stride. Handing the screen back is the safe thing.
                uprintf("gfxd: out of memory for the new back buffer, quitting\n");
                running = false;
                break;
            }
            wmScreenResize(cast(int)info.width, cast(int)info.height);
            sceneDirty = true;
            break;

        case GFX_EV_KEY:
            if ((ev.c & GFX_MOD_CTRL) != 0 && ev.b == 17) // Ctrl+Q (ASCII control code 17)
                running = false;
            else
                wmHandleKey(ev);
            break;

        case GFX_EV_MOUSE:
            wmHandleMouse(ev);
            cursorVisible = true;
            cursorDirty = true; // the cursor moved (a drag or click may also change the scene: see wmTakeDamage)
            break;

        case GFX_EV_MOUSE_REL:
            wmHandleMouseRel(ev);
            cursorVisible = false;
            break;

        default:
            break;
    }
}

int main(string[] args)
{
    GfxInfo info;
    if (ugfxInfo(&info) != 0)
    {
        uprintf("gfxd: no graphics available\n");
        return 1;
    }
    if (!renderInit(info.width, info.height))
    {
        uprintf("gfxd: out of memory for the back buffer\n");
        return 1;
    }
    wmInit(cast(int)info.width, cast(int)info.height);
    wmResizeSupported = (info.flags & GFX_INFO_RESIZE) != 0;
    if (!wmResizeSupported)
        uprintf("gfxd: the kernel cannot replace surfaces (it is older than this gfxd): windows will not be resizable\n");

    // From here on we own the screen. Programs that are already running are announced
    // as GFX_EV_SURFACE_NEW, the first event is for them.
    if (ugfxServerBegin() != 0)
    {
        uprintf("gfxd: a graphics server is already running\n");
        return 1;
    }
    uprintf("gfxd: started. Ctrl+F1 shell, Ctrl+F2 server, Ctrl+F3 kill it, Ctrl+Q quit\n");

    ulong lastFrame = 0;
    while (running)
    {
        long timeout = -1;
        bool sceneWork = sceneDirty || renderHasDamage;
        if ((sceneWork || cursorDirty) && renderVisible)
        {
            ulong since = uticks() - lastFrame;
            timeout = (!sceneWork || since >= FRAME_MS) ? 0 : cast(long)(FRAME_MS - since);
        }

        GfxEvent ev;
        int got = ugfxPoll(&ev, timeout);
        while (got == 1)
        {
            handleEvent(&ev);
            got = ugfxPoll(&ev, 0); // everything that is already waiting
        }
        if (got < 0)
            break; // not the server any more

        // Relative or absolute mouse: follows the window that has the keyboard. The cursor is not shown in relative mode
        wmSyncMouseMode(renderVisible);
        bool showCursor = !wmRelMouseActive();
        if (showCursor != cursorVisible)
        {
            cursorVisible = showCursor;
            cursorDirty = true; // erase it, or draw it where it was
        }

        // What the window manager changed (moves, raising, focus, new/gone windows)
        int dx, dy, dw, dh;
        if (wmTakeDamage(&dx, &dy, &dw, &dh))
            renderAddDamage(dx, dy, dw, dh);
        
        bool frameDue = uticks() - lastFrame >= FRAME_MS;
        if (renderVisible && (sceneDirty || renderHasDamage) && frameDue)
        {
            if (sceneDirty)
            {
                renderFrame(cursorVisible); // start or screen regained: recompose and present everything
            }
            else
            {
                if (cursorDirty)
                    renderCursorMove(cursorVisible); // remove the old cursor before applying window damage
                if (renderHasDamage)
                    renderFlushDamage(cursorVisible); // window content: only the changed area, with the cursor restored
            }
            sceneDirty = false;
            cursorDirty = false;
            lastFrame = uticks();
        }
        else if (renderVisible && cursorDirty && !sceneDirty)
        {
            renderCursorMove(cursorVisible); // cursor only, no frame cap
            cursorDirty = false;
        }
    }

    ugfxServerEnd(); // the shell gets the screen back
    renderRelease();
    uputs("gfxd: stopped\n");
    return 0;
}
