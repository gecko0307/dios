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

module ulib.gfx.proto;

/**
 * DIOS graphics protocol.
 *
 * The system calls of the kernel's graphics subsystem and the structures that go through them.
 *
 * Two roles:
 *   client - a normal program that wants a drawable area: ugfxSurfaceCreate(), draw into the
 *            pixels, ugfxSurfaceCommit(), react to events from ugfxPoll(). Most programs
 *            should use ulib.gfx.window instead of calling these directly.
 *   server - THE program that shows the clients' surfaces on screen (src/user/gfxd).
 *            ugfxServerBegin() takes the screen; ugfxPoll() delivers what happens; the
 *            server maps surfaces, composes them in a back buffer and ugfxServerPresent()s it.
 *
 * Pixels are 32 bit, 0x00RRGGBB, rows are `stride` bytes apart.
 */

import ulib.dios.sys;

enum ulong SYS_GFX                 = SYS_EXT1;
enum ulong SYS_GFX_INFO            = SYS_GFX + 0;
enum ulong SYS_GFX_SERVER_BEGIN    = SYS_GFX + 1;
enum ulong SYS_GFX_SERVER_END      = SYS_GFX + 2;
enum ulong SYS_GFX_SERVER_PRESENT  = SYS_GFX + 3;
enum ulong SYS_GFX_SERVER_MAP      = SYS_GFX + 4;
enum ulong SYS_GFX_SERVER_UNMAP    = SYS_GFX + 5;
enum ulong SYS_GFX_SURFACE_CREATE  = SYS_GFX + 6;
enum ulong SYS_GFX_SURFACE_COMMIT  = SYS_GFX + 7;
enum ulong SYS_GFX_SURFACE_DESTROY = SYS_GFX + 8;
enum ulong SYS_GFX_SEND            = SYS_GFX + 9;
enum ulong SYS_GFX_POLL            = SYS_GFX + 10;

// Event types (GfxEvent.type). Meaning of the fields a, b, c, d:
enum uint GFX_EV_NONE           = 0;

// kernel -> server
enum uint GFX_EV_SURFACE_NEW    = 1;    // surface; a = width, b = height, c = owner task id, d = id of the surface it replaces (0: none)
enum uint GFX_EV_SURFACE_DAMAGE = 2;    // surface; a, b, c, d = x, y, w, h that changed (merged)
enum uint GFX_EV_SURFACE_GONE   = 3;    // surface; the owner is gone. Drop it, then ugfxServerUnmap() it
enum uint GFX_EV_VISIBLE        = 4;    // a = 1: you own the screen now (repaint ALL), 0: you lost it
enum uint GFX_EV_KEY            = 16;   // a = set-1 scancode, b = ASCII (0: none), c = GFX_MOD_*. Presses only
enum uint GFX_EV_MOUSE          = 17;   // a = x, b = y, c = buttons (1 left, 2 right, 4 middle), d = wheel delta

// kernel -> client
enum uint GFX_EV_SERVER         = 32;   // surface; a = 1: a server is running now, 0: it stopped

// server -> client: conventions only, the kernel passes them on untouched
enum uint GFX_EV_FOCUS          = 33;   // a = 1 gained, 0 lost keyboard focus
enum uint GFX_EV_CLOSE          = 34;   // the user asked to close the window
enum uint GFX_EV_RESIZE         = 35;   // a, b = width, height the window manager wants for the drawable area (see below)
enum uint GFX_EV_MOUSE_LEAVE    = 36;   // the pointer left the window's drawable area

// From here on: free for you. Clients may only send these (to the server); the server may send anything.
enum uint GFX_EV_USER           = 0x1000;

// client -> server: requests to the window manager of gfxd (the kernel passes them on untouched).
// 0x1000 .. 0x10FF is reserved for these; use GFX_EV_USER + 0x100 or above for your own events.
enum uint GFX_EV_WM_HINTS       = GFX_EV_USER + 0;  // surface; a = GFX_WIN_* flags, b, c = x, y (only with GFX_WIN_POSITION)
enum uint GFX_EV_WM_LIMITS      = GFX_EV_USER + 1;  // surface; a, b = smallest width, height the user may resize it to, c, d = largest (0: no limit)
enum uint GFX_EV_WM_RESIZE_REFUSED = GFX_EV_USER + 2;   // surface; a, b = the size from a GFX_EV_RESIZE that the client did not take
enum uint GFX_EV_WM_TASK_ACTION = GFX_EV_USER + 3;  // desktop -> server; a = taskbar window id to activate/minimize
enum uint GFX_EV_WM_TASK_STATE  = GFX_EV_USER + 4;  // server -> desktop; a = window id, b = owner task id, c = GFX_TASK_*, d = present
enum uint GFX_EV_WM_TASK_RESET  = GFX_EV_USER + 5;  // server -> desktop; clear taskbar windows before a state snapshot
enum uint GFX_EV_WM_TITLE       = GFX_EV_USER + 6;  // client -> server; one chunk of the title: a-d = 16 bytes of it, reserved = GFX_TITLE_* (see below)
enum uint GFX_EV_WM_TASK_TITLE  = GFX_EV_USER + 7;  // server -> desktop; one chunk: a = window id, b-d = 12 bytes of the title, reserved = GFX_TITLE_*
enum uint GFX_EV_WM_OPACITY     = GFX_EV_USER + 8;  // client -> server; a = whole-window opacity, 0 transparent .. 255 opaque

/*
 * Window titles. A title is up to GFX_WM_TITLE_MAX bytes (without the terminating NUL), longer than what one event can
 * hold, so it is sent in chunks, in order, one event each, the first with index 0:
 *
 *   GfxEvent.reserved = index | GFX_TITLE_LAST (the flag only on the last chunk)
 *   bytes of the chunk: little endian in a, b, c, d (GFX_EV_WM_TITLE: GFX_WM_TITLE_CHUNK bytes per event), or in
 *                       b, c, d (GFX_EV_WM_TASK_TITLE, where `a` is the window id: GFX_WM_TASK_TITLE_CHUNK bytes)
 *
 * Bytes after the end of the title are 0. A title of n bytes needs max(1, ceil(n / chunk size)) chunks; the empty title
 * is one chunk. The receiver puts the chunks together and takes the new title when the one with GFX_TITLE_LAST arrives.
 * A chunk that does not follow the previous one (index 0 always starts a new title) throws away what was collected.
 */
enum uint GFX_WM_TITLE_MAX = 63;
enum uint GFX_WM_TITLE_CHUNK = 16;              // bytes of title per GFX_EV_WM_TITLE
enum uint GFX_WM_TASK_TITLE_CHUNK = 12;         // bytes of title per GFX_EV_WM_TASK_TITLE
enum uint GFX_TITLE_LAST = 0x100;               // GfxEvent.reserved: this is the last chunk
enum uint GFX_TITLE_INDEX_MASK = 0xFF;          // GfxEvent.reserved: the chunk number
enum uint GFX_WM_TITLE_BUF = ((GFX_WM_TITLE_MAX + GFX_WM_TITLE_CHUNK) / GFX_WM_TITLE_CHUNK) * GFX_WM_TITLE_CHUNK;
                                                // a buffer that holds all chunks of a title (and the NUL)
enum uint GFX_WM_TASK_TITLE_BUF = ((GFX_WM_TITLE_MAX + GFX_WM_TASK_TITLE_CHUNK) / GFX_WM_TASK_TITLE_CHUNK) * GFX_WM_TASK_TITLE_CHUNK;

// GfxEvent.a of GFX_EV_WM_HINTS: how the window manager treats the window. The flags are independent.
enum uint GFX_WIN_BORDERLESS = 1;       // no frame, no title bar, no close button: the window is just its drawable area
enum uint GFX_WIN_FIXED      = 2;       // the user cannot move it (it still can be given a position with GFX_WIN_POSITION)
enum uint GFX_WIN_BOTTOM     = 4;       // always below all other windows; clicking it does not raise it above them
enum uint GFX_WIN_POSITION   = 8;       // b, c are the screen position of the top left corner of the drawable area
enum uint GFX_WIN_TOP        = 16;      // always above all other windows (popup menus, tooltips). Wins over GFX_WIN_BOTTOM
enum uint GFX_WIN_RESIZABLE  = 32;      // the user can drag its edges and corners; the client gets GFX_EV_RESIZE (ignored with GFX_WIN_BORDERLESS)
enum uint GFX_WIN_NOFOCUS    = 64;      // clicking this window does not give it keyboard focus
enum uint GFX_WIN_ALL        = 127;

// GfxEvent.c of GFX_EV_WM_TASK_STATE
enum int GFX_TASK_MINIMIZED = 1;
enum int GFX_TASK_FOCUSED   = 2;

// Desktop backgrounds and bottom-layer widgets are BORDERLESS | FIXED | BOTTOM | POSITION.
enum uint GFX_WIN_DESKTOP    = GFX_WIN_BORDERLESS | GFX_WIN_FIXED | GFX_WIN_BOTTOM | GFX_WIN_POSITION;

// A popup menu or a tooltip is BORDERLESS | FIXED | TOP | POSITION.
enum uint GFX_WIN_POPUP      = GFX_WIN_BORDERLESS | GFX_WIN_FIXED | GFX_WIN_TOP | GFX_WIN_POSITION;

/*
 * Resizing. A surface has a fixed size, so a window is resized by replacing its surface:
 *
 *   1. The client creates a new surface of the new size and says which one it replaces
 *      (GfxSurfaceDesc.replaces). The server gets GFX_EV_SURFACE_NEW with `d` = the old id.
 *   2. The client puts its picture into the new surface, commits it and destroys the old one.
 *   3. The server keeps showing the old surface until the new one is committed for the first time,
 *      then swaps them: same window, same place, no flicker. The old surface is unmapped.
 *
 * Anybody can do step 1 - windowResize() in ulib.gfx.window is a program resizing its own window.
 * When the USER drags an edge of a GFX_WIN_RESIZABLE window, gfxd asks the client with GFX_EV_RESIZE
 * (a, b = the size it wants; sent for the surface that is current; at most one request at a time).
 * The client answers by doing steps 1 to 2 - windowPoll() does that by itself - or with
 * GFX_EV_WM_RESIZE_REFUSED if it cannot or does not want to. A client may answer with another size
 * than it was asked for (a terminal rounding to whole characters): the window gets what it made.
 */

// Limits of the kernel for a surface (gfx_surface_create fails above them)
enum uint  GFX_MAX_SIDE          = 4096;                        // pixels, width and height
enum ulong GFX_MAX_SURFACE_BYTES = 32UL * 1024 * 1024;

// GfxEvent.c of GFX_EV_KEY
enum uint GFX_MOD_SHIFT = 1;
enum uint GFX_MOD_CTRL  = 2;
enum uint GFX_MOD_CAPS  = 4;
enum uint GFX_MOD_EXT   = 8;            // arrow keys, Home, End, Delete...

// GfxEvent.c of GFX_EV_MOUSE
enum uint GFX_BTN_LEFT   = 1;
enum uint GFX_BTN_RIGHT  = 2;
enum uint GFX_BTN_MIDDLE = 4;

// GfxInfo.flags
enum uint GFX_INFO_SERVER  = 1;         // a server is running
enum uint GFX_INFO_VISIBLE = 2;         // ... and it has the screen
enum uint GFX_INFO_RESIZE  = 4;         // the kernel supports replacing a surface (GfxSurfaceDesc.replaces); without it no resizing

struct GfxInfo
{
    uint width;         // Screen width in pixels
    uint height;        // Screen height in pixels
    uint flags;         // GFX_INFO_*
    uint serverTask;    // Task id of the server, 0 if none
}

struct GfxRect
{
    int x, y, w, h;
}

struct GfxSurfaceDesc
{
    uint id;            // Create: out. server map: in
    uint width;         // Create: in. server map: out
    uint height;        // Create: in. server map: out
    uint stride;        // Out: bytes per row
    uint* pixels;       // Out: first pixel, in the address space of the caller
    uint owner;         // Server map: out: task id of the owner
    uint replaces;      // Create: in: id of one of your surfaces that this one takes over from (0: none), see "Resizing". 0 on output
}

struct GfxEvent
{
    uint type;          // GFX_EV_*
    uint surface;       // The surface it is about, 0 if none
    int a, b, c, d;     // Type-dependent payload
    uint time;          // Milliseconds since boot
    uint reserved;
}

static assert(GfxInfo.sizeof == 16);
static assert(GfxRect.sizeof == 16);
static assert(GfxSurfaceDesc.sizeof == 32);
static assert(GfxEvent.sizeof == 32);

extern(C):

/// Gets the kernel graphics info (screen size; whether a graphics server is running). Returns 0 on success.
int ugfxInfo(GfxInfo* info) @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_INFO, cast(ulong)info, 0, 0);
}

/**
 * Next event for this program (the server's events, if it is the server). Waits up to
 * `timeoutMs` milliseconds: 0 = do not wait, negative = wait for as long as it takes.
 * Returns 1 if `ev` was filled in, 0 on timeout, -1 on error.
 */
int ugfxPoll(GfxEvent* ev, long timeoutMs) @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_POLL, cast(ulong)ev, cast(ulong)timeoutMs, 0);
}

/**
 * Sends an event. From a client: to the server (type must be >= GFX_EV_USER; `surface` is
 * one of yours or 0). From the server: to the owner of `surface` (any type). Returns 0 on success.
 */
int ugfxSend(uint surface, const(GfxEvent)* ev) @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_SEND, cast(ulong)surface, cast(ulong)ev, 0);
}

// Client

/**
 * Creates a drawable area: fill in `width` and `height`; on success `id`, `stride` and
 * `pixels` are set and 0 is returned. The pixels start out black (0).
 */
int ugfxSurfaceCreate(GfxSurfaceDesc* desc) @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_SURFACE_CREATE, cast(ulong)desc, 0, 0);
}

/// Tells the server that `rect` part of the surface is changed (`null`: all of it).
int ugfxSurfaceCommit(uint surface, const(GfxRect)* rect) @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_SURFACE_COMMIT, cast(ulong)surface, cast(ulong)rect, 0);
}

/// Gives the surface back. Its pixels are no longer yours.
int ugfxSurfaceDestroy(uint surface) @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_SURFACE_DESTROY, cast(ulong)surface, 0, 0);
}

// Server

/**
 * Becomes the graphics server and takes the screen. Fails (-1) if there already is one.
 * Surfaces of programs that are already running are announced as GFX_EV_SURFACE_NEW.
 */
int ugfxServerBegin() @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_SERVER_BEGIN, 0, 0, 0);
}

/// Gives up the server role (the shell gets the screen back). Also happens when the program exits.
int ugfxServerEnd() @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_SERVER_END, 0, 0, 0);
}

/**
 * Copies the back buffer to the screen: all of it, or just `rect`. `pixels` is a
 * screen-sized buffer of 0x00RRGGBB pixels whose rows are `pitchBytes` apart (0: tightly
 * packed, width * 4). Returns 1 if it was copied, 0 if the shell has the screen right now
 * (nothing happened), -1 on error.
 */
int ugfxServerPresent(const(uint)* pixels, const(GfxRect)* rect, uint pitchBytes) @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_SERVER_PRESENT, cast(ulong)pixels, cast(ulong)rect, cast(ulong)pitchBytes);
}

/**
 * Maps the surface `desc.id` into this program: on success width, height, stride, pixels
 * and owner are set. Mapping twice gives the same address.
 */
int ugfxServerMap(GfxSurfaceDesc* desc) @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_SERVER_MAP, cast(ulong)desc, 0, 0);
}

/**
 * Lets go of a mapped surface. Do this after GFX_EV_SURFACE_GONE, once nothing uses its
 * pixels any more: the memory is only freed then.
 */
int ugfxServerUnmap(uint surface) @nogc nothrow
{
    return cast(int)sys_call(SYS_GFX_SERVER_UNMAP, cast(ulong)surface, 0, 0);
}
