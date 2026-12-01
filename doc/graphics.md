# The Graphics Stack

The DIOS kernel does not draw windows by itself. Instead, it provides a protocol that connects a userspace graphics server (the program that draws windows) with graphics clients (applications that need a window) using shared memory. This allows to implement any type of graphical interface entirely in the userspace. DIOS has a built-in graphics server, GFXD, that implements classic windowed interface.

The screen belongs either to the console (the kernel shell) or to the graphics server. `Ctrl+F1` shows the shell, `Ctrl+F2` shows the server, `Ctrl+F3` stops it. If the server crashes, the console comes back. While the server is on screen the console keeps drawing into its scene buffer, so the shell is exactly as it was when you return to it.

A client asks for a drawable BGRA pixel buffer of WxH (4 bytes per pixel, 0xAARRGGBB in little-endian). The kernel allocates the pages and maps them into the client, and into the server when it asks. The client draws, then "commits" (damage rectangle); the server sees that and composes. Pages are freed only when nobody can touch them any more: a surface whose owner is gone stays alive until the server has unmapped it.

The server draws into its own back buffer and asks the kernel to copy it (or a rectangle of it) to video memory. The kernel only does that while the server is on screen, so a server that does not know it was switched away can do no harm.

## Graphics Protocol API

### Constants

Events:

- `GFX_EV_NONE` (0)

From the kernel to the server:

- `GFX_EV_SURFACE_NEW (1) - surface created; a = width, b = height, c = owner task id, d = id of the surface it replaces (0: none)
- `GFX_EV_SURFACE_DAMAGE` (2) - surface damaged; a, b, c, d = x, y, w, h that changed (merged)
- `GFX_EV_SURFACE_GONE (3) - surface owner is gone. Drop it, then `ugfxServerUnmap` it
- `GFX_EV_VISIBLE (4) - a = 1: you own the screen now (repaint ALL), 0: you lost it
- `GFX_EV_KEY` (16) - a = set-1 scancode, b = ASCII (0: none), c = `GFX_MOD_*`. Presses only
- `GFX_EV_MOUSE` (17) - a = x, b = y, c = buttons (1 left, 2 right, 4 middle), d = wheel delta

From the kernel to the client:

- `GFX_EV_SERVER` (32) - a = 1: a server is running now, 0: it stopped

From the server to the client:

- `GFX_EV_FOCUS` (33) - a = 1 gained, 0 lost keyboard focus
- `GFX_EV_CLOSE` (34) - the user asked to close the window
- `GFX_EV_RESIZE` (35) - a, b = width, height the window manager wants for the drawable area
- `GFX_EV_MOUSE_LEAVE` (36) - the pointer left the window's drawable area
- `GFX_EV_WM_TASK_STATE` - a = stable window id, b = owner task id, c = `GFX_TASK_*`, d = 1 present / 0 removed
- `GFX_EV_WM_TASK_RESET` - clear the task list before a task-state snapshot
- `GFX_EV_WM_TASK_TITLE` - a = stable window id, b, c, d, reserved = NUL-terminated title (max 15 bytes)

Multi-directional:

- `GFX_EV_USER` (0x1000) - from here: custom events

From the client to the server (requests to the window manager, 0x1000..0x10FF range is reserved for these):

- `GFX_EV_WM_HINTS` = `GFX_EV_USER + 0` - surface; a = `GFX_WIN_*` flags, b, c = x, y (only with `GFX_WIN_POSITION`)
- `GFX_EV_WM_LIMITS` = `GFX_EV_USER + 1` - surface; a, b = smallest width, height the user may resize it to, c, d = largest (0: no limit)
- `GFX_EV_WM_RESIZE_REFUSED` = `GFX_EV_USER + 2` - surface; a, b = the size from a `GFX_EV_RESIZE` that the client did not take.
- `GFX_EV_WM_TASK_ACTION` = `GFX_EV_USER + 3` - desktop taskbar request; a = stable window id to activate or minimize
- `GFX_EV_WM_TITLE` = `GFX_EV_USER + 6` - client window title, packed into a, b, c, d (max 15 bytes)

`GFX_TASK_MINIMIZED` and `GFX_TASK_FOCUSED` are the state bits in `GFX_EV_WM_TASK_STATE.c`.

### Types

```d
struct GfxInfo
{
    uint width;         // display width in pixels
    uint height;        // display height in pixels
    uint flags;         // `GFX_INFO_*`
    uint serverTask;    // task id of the server, 0 if none is running
}
```

```d
struct GfxRect
{
    int x, y, w, h;
}
```

```d
struct GfxSurfaceDesc
{
    uint id;           // surface ID
    uint width;        // surface width in pixels
    uint height;       // surface height in pixels
    uint stride;       // bytes per row
    uint* pixels;      // pointer to the first (upper-left) pixel
    uint owner;        // task ID of the owner
    uint replaces;     // on create: ID of a surface that this one takes over from (0: none). 0 on output
}
```

```d
struct GfxEvent
{
    uint type;          // GFX_EV_*
    uint surface;       // the surface it is about, 0 if none
    int a, b, c, d;     // Type-dependent payload
    uint time;          // milliseconds since boot
    uint reserved;
}
```

### Functions

`int ugfxInfo(GfxInfo* info)`

Gets the kernel graphics info (screen size; whether a graphics server is running). Returns 0 on success.

`int ugfxPoll(GfxEvent* ev, long timeoutMs)`

Next event for this program (the server's events, if it is the server). Waits up to `timeoutMs` milliseconds: 0 = do not wait, negative = wait for as long as it takes. Returns 1 if `ev` was filled in, 0 on timeout, -1 on error.

`int ugfxSend(uint surface, const(GfxEvent)* ev)`

Sends an event. From a client: to the server (type must be >= GFX_EV_USER; `surface` is one of yours or 0). From the server: to the owner of `surface` (any type). Returns 0 on success.

`int ugfxSurfaceCreate(GfxSurfaceDesc* desc)`

Creates a drawable area: fill in `width` and `height`; on success `id`, `stride` and `pixels` are set and 0 is returned. The pixels start out black (0).

`int ugfxSurfaceCommit(uint surface, const(GfxRect)* rect)`

Tells the server that `rect` part of the surface is changed (`null`: all of it).

`int ugfxSurfaceDestroy(uint surface)`

Gives the surface back. Its pixels are no longer yours.

`int ugfxServerBegin()`

Application becomes the graphics server and takes the screen. Fails (returns -1) if there already is one. Surfaces of programs that are already running are announced as `GFX_EV_SURFACE_NEW`.

`int ugfxServerEnd()`

Gives up the server role. The shell gets the screen back. Also happens when the program exits.

`int ugfxServerPresent(const(uint)* pixels, const(GfxRect)* rect, uint pitchBytes)`

Copies the back buffer to the screen: all of it, or just `rect`. `pixels` is a screen-sized buffer of `0x00RRGGBB` pixels whose rows are `pitchBytes` apart (0: tightly packed, `width * 4`). Returns 1 if it was copied, 0 if the shell has the screen right now (nothing happened), -1 on error.

`int ugfxServerMap(GfxSurfaceDesc* desc)`

Maps the surface `desc.id` into this program: on success width, height, stride, pixels and owner are set. Mapping twice gives the same address.

`int ugfxServerUnmap(uint surface)`

Lets go of a mapped surface. Do this after GFX_EV_SURFACE_GONE, once nothing uses its pixels any more: the memory is only freed then.

## Canvas

TODO

## Window

`bool windowCreate(Window* win, uint width, uint height)`

Opens a window of `width` x `height` pixels. Returns `false` if it could not be created (too big, too many windows, out of memory).

`void windowSetHints(Window* win, uint flags, int x, int y)`

Asks the window manager to treat the window in a special way: `flags` is a combination of `GFX_WIN_*` (0 = an ordinary window again). With `GFX_WIN_POSITION` the window is put at x, y on the screen (its top left drawable pixel); without it x and y are ignored and the window stays where it is.

`GFX_WIN_NOFOCUS` prevents clicks from giving a window keyboard focus. A desktop taskbar uses it on a separate top-layer surface. GFXD sends task-state reset and update events to the desktop window; sending `GFX_EV_WM_TASK_ACTION` from a desktop-owned surface activates the requested window, or minimizes it when it already has focus. Minimization is handled entirely by GFXD; the kernel does not suspend the application.

`void windowSetTitle(Window* win, const(char)[] title)`

Sets the name shown on the desktop taskbar. GFXD keeps up to 15 bytes per window and sends the title to the desktop manager; the window library retains it and resends it when a graphics server starts. If no title is set, the taskbar falls back to the owner task ID.

`void windowSetPosition(Window* win, int x, int y)`

Moves a window that has the `GFX_WIN_POSITION` hint (or gives it one) to x, y on the screen.

`bool windowCreateDesktop(Window* win, uint width, uint height, int x, int y)`

Opens a window for a desktop background or bottom-layer widget: no frame, cannot be moved by the user, always below all other windows, at x, y on the screen. The size of the screen is in `ugfxInfo`.

`bool windowCreatePopup(Window* win, uint width, uint height, int x, int y)`

Opens a window for a popup menu or a tooltip: no frame, cannot be moved by the user, always above all other windows, at x, y on the screen. The window gets the keyboard focus when it appears, so `GFX_EV_FOCUS` with a == 0 is the moment to close a menu: the user clicked elsewhere. Returns false if the window could not be created, like `windowCreate`.

`void windowCommit(Window* win)`

Tells the server that all of the window changed.

`void windowCommitRect(Window* win, int x, int y, int w, int h)`

Tells the server that only `x`, `y`, `w`, `h` changed (cheaper when it can do something with that).

`bool windowPoll(Window* win, GfxEvent* ev, long timeoutMs)`

The next event for this program (see `GFX_EV_*`). Waits up to `timeoutMs`: 0 = do not wait, negative = for as long as it takes. False if there was none. Typical events for a window: `GFX_EV_KEY`, `GFX_EV_MOUSE` (coordinates relative to the window), `GFX_EV_FOCUS`, `GFX_EV_CLOSE`; and `GFX_EV_SERVER` (a server started or stopped).

`void windowClose(Window* win)`

Closes the window. The canvas must not be used afterwards.
