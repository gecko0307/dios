# The Graphics Protocol

The DIOS kernel does not draw windows by itself. Instead, it manages the hardware framebuffer (supplied by the Limine bootloader) and implements a protocol that connects a userspace graphics server (the program that draws graphics) with graphics clients (applications that need graphics). This allows to implement any type of graphical interface entirely in the userspace. DIOS has a built-in graphics server, GFXD. It is also the window manager: it maps application surfaces, decides their order and focus, draws decorations, routes keyboard and mouse events to clients, combines the desktop and windows in memory, and presents the result through a kernel call.

The screen belongs either to the console (the kernel shell) or to the graphics server. `Ctrl+F1` shows the shell, `Ctrl+F2` shows the server, `Ctrl+F3` stops it. If the server crashes, the console comes back. While the server is on screen the console keeps drawing into its scene buffer, so the shell is exactly as it was when you return to it.

The current presentation path is software composition and memory copying to the framebuffer; this protocol is not a GPU-accelerated graphics API. The server draws into its own back buffer and asks the kernel to copy it (or a rectangular region of it) to video memory. The kernel only does that while the server is on screen, so a server that does not know it was switched away can do no harm.

The desktop manager is a separate client; it draws the wallpaper and taskbar and can launch applications.

## Comparison with Other Graphics Subsystems

| Responsibility | DIOS | Unix / X Window System | Unix / Wayland | Windows |
| --- | --- | --- | --- | --- |
| Display and input endpoint | Kernel framebuffer and input subsystems, exposed to the userspace server through syscalls and events | The X server owns the display and input hardware (via DDX drivers, KMS, libinput) and serves X clients | Kernel DRM/KMS and libinput (evdev) subsystems | Kernel subsystem (`win32k.sys`) and WDDM drivers manage display hardware and raw input, exposing Win32 APIs to clients |
| Window manager | Part of GFXD server | A separate window manager client that controls placement, stacking, focus, and decorations | Part of the compositor (Mutter, KWin, Sway, Weston, ...) | Kernel-space window manager (`win32k.sys`), which governs window hierarchy, focus, and message routing |
| Composition | GFXD server composes client surfaces (shared memory), then presents the frame via a system call | A separate compositing manager is optional in the traditional model; X clients can also draw through the X server | A compositor combines client surfaces (shared memory or DMA-BUF) and presents the frame via DRM/KMS | Userspace Desktop Window Manager (`dwm.exe`) composes client surfaces and renders decorations via DirectX |
| Desktop shell | Separate application (`desktop.elf`) | Separate application | Separate application | Separate application (`explorer.exe`) |

DIOS graphics stack is conceptually closest to Wayland, combining the display server, window manager, and compositor in one userspace process. Unlike the usual X11 split, GFXD unifies those roles; unlike Windows, its graphics server and desktop manager are ordinary userspace programs. Compared to Wayland, DIOS has no socket layer, no serialization and no fd passing: Wayland's protocol sits on top of the OS's general-purpose IPC, while DIOS has dedicated graphics system calls instead. The entire kernel interface is 11 syscalls and a single 32-byte event structure; window management features are conventions carried in user-defined events, which the kernel forwards without interpreting. This makes the protocol much smaller than Wayland plus xdg-shell, at the cost of features Wayland provides through its extensions (multiple outputs, scaling, clipboard, pixel format negotiation and buffer synchronization).

## Graphics Protocol API

### Graphics Information

```d
struct GfxInfo
{
    uint width;         // display width in pixels
    uint height;        // display height in pixels
    uint flags;         // `GFX_INFO_*`
    uint serverTask;    // task id of the server, 0 if none is running
}
```

### Surfaces

A surface is a drawable area simultaneously owned by the server and the client using shared memory. A client asks for a BGRX pixel buffer (4 bytes per pixel, 0xXXRRGGBB in little-endian). The kernel allocates the memory pages and maps them into the client, and into the server when it asks. The client draws to the surface, then "commits" (damages a rectangle). The server sees that and composes the surface. Memory pages are freed only when nobody can use them any more; a surface whose owner client is gone stays alive until the server unmaps it.

On the client side, surfaces are created using `ugfxSurfaceCreate` function that accepts the following descriptor structure:

```d
struct GfxSurfaceDesc
{
    uint id;           // surface ID (output)
    uint width;        // surface width in pixels (input)
    uint height;       // surface height in pixels (input)
    uint stride;       // bytes per row (output)
    uint* pixels;      // pointer to the first (upper-left) pixel (output)
    uint owner;        // task ID of the owner (output)
    uint replaces;     // ID of a surface that this one should replace; 0: none (input)
}
```

A surface has a fixed size, so a window is resized by replacing its surface:

1. The client creates a new surface of the new size and says which one it replaces (`GfxSurfaceDesc.replaces`). The server gets `GFX_EV_SURFACE_NEW` with `d` = the old surface ID.
2. The client puts its picture into the new surface, commits it and destroys the old one.
3. The server keeps showing the old surface until the new one is committed for the first time, then swaps them. The old surface is unmapped.

`GFX_SURFACE_CREATE_HIDDEN` (1) is a surface creation flag. It makes GFXD keep a new window hidden until the client sends `GFX_EV_WM_VISIBILITY` with `a = 1`. Window-library windows are created with this flag and shown automatically on their first commit.

### Events

Inter-process communication in the graphics stack works via kernel-based event passing. All events are described using `GfxEvent` structure:

```d
struct GfxEvent
{
    uint type;       // GFX_EV_*, see below
    uint surface;    // The surface it is about, 0 if none
    int a, b, c, d;  // Type-dependent payload
    uint time;       // Milliseconds since boot
    uint reserved;
}
```

Fields a, b, c, d are used to pass event parameters. Their meaning depends on the event type.

Event type constants:

- `GFX_EV_NONE` (0)

From the kernel to the server:

- `GFX_EV_SURFACE_NEW` (1) - surface created; a = width; b = height; c = owner process ID; d = id of the surface it replaces (0: none); `reserved` = creation flags
- `GFX_EV_SURFACE_DAMAGE` (2) - surface damaged; a, b, c, d = x, y, w, h that changed (merged)
- `GFX_EV_SURFACE_GONE` (3) - surface owner is gone. Drop it, then `ugfxServerUnmap` it
- `GFX_EV_VISIBLE` (4) - a = 1: you own the screen now (repaint all), a = 0: you lost it
- `GFX_EV_SCREEN` (5) - screen resized; a = new screen width, b = new screen height
- `GFX_EV_KEY` (16) - a = set-1 scancode; b = ASCII (0: none); c = `GFX_MOD_*`. Presses only
- `GFX_EV_MOUSE` (17) - a = x; b = y; c = mouse buttons (1 = left, 2 = right, 4 = middle); d = mouse wheel delta

From the kernel to the client:

- `GFX_EV_SERVER` (32) - a = 1: a server is running now, 0: it stopped

From the server to the client:

- `GFX_EV_FOCUS` (33) - a = 1 gained, 0 lost keyboard focus
- `GFX_EV_CLOSE` (34) - the user asked to close the window
- `GFX_EV_RESIZE` (35) - a, b = width, height the window manager wants for the drawable area
- `GFX_EV_MOUSE_LEAVE` (36) - the pointer left the window's drawable area

Multi-directional:

- `GFX_EV_USER` (0x1000) - from here: custom events

Window manager events, 0x1000..0x10FF range is reserved for these:

- `GFX_EV_WM_HINTS` = `GFX_EV_USER + 0` - [client -> server] surface; a = `GFX_WIN_*` flags; b, c = x, y (required when `GFX_WIN_POSITION` is set)
- `GFX_EV_WM_LIMITS` = `GFX_EV_USER + 1` - [client -> server] surface; a, b = smallest width, height the user may resize it to; c, d = largest (0: no limit)
- `GFX_EV_WM_RESIZE_REFUSED` = `GFX_EV_USER + 2` - [client -> server] surface; a, b = the size from a `GFX_EV_RESIZE` that the client did not take.
- `GFX_EV_WM_TASK_ACTION` = `GFX_EV_USER + 3` - [desktop manager -> server] taskbar task activated/minimized; a = window ID
- `GFX_EV_WM_TASK_STATE` = `GFX_EV_USER + 4` - [server -> desktop] task state changed; a = window ID; b = owner task id; c = `GFX_TASK_*` state flags; d = present (1)/removed (0)
- `GFX_EV_WM_TASK_RESET` = `GFX_EV_USER + 5` - [server -> desktop] clear taskbar windows before a state snapshot
- `GFX_EV_WM_TITLE` = `GFX_EV_USER + 6` - [client -> server] window title: a-d = 16 bytes of it, reserved = `GFX_TITLE_*`
- `GFX_EV_WM_TASK_TITLE` = `GFX_EV_USER + 7` - [server -> desktop] send one chunk of the window title: a = window ID; b-d = 12 bytes of the title; reserved = `GFX_TITLE_*`
- `GFX_EV_WM_OPACITY` = `GFX_EV_USER + 8` - [client -> server] whole-window opacity: a = 0 (transparent) through 255 (opaque)
- `GFX_EV_WM_VISIBILITY` = `GFX_EV_USER + 9` - [client -> server] a = 1 to show the window, 0 to hide it
- `GFX_EV_WM_SCREEN` = `GFX_EV_USER + 10` - [server -> client] screen resized; a, b = new screen size

### Window Hints

Hint is a bit flag that indicates a boolean property of the window. It is passed to the server as `GfxEvent.a` of `GFX_EV_WM_HINTS` event.

- `GFX_WIN_BORDERLESS` (1) - no window decoration, the window is just its drawable area
- `GFX_WIN_FIXED` (2) - the user cannot move the window (it can still be given a fixed position by setting `GFX_WIN_POSITION`)
- `GFX_WIN_BOTTOM` (4) - always below all other windows; clicking it does not raise it above them
- `GFX_WIN_POSITION` (8) - `GfxEvent.b`, `GfxEvent.c` are the screen position of the top left corner of the drawable area
- `GFX_WIN_TOP` (16) - always above all other windows (popup menus, tooltips). Wins over `GFX_WIN_BOTTOM`
- `GFX_WIN_RESIZABLE` (32) - the user can drag window's edges and corners; the client receives `GFX_EV_RESIZE` events (ignored when `GFX_WIN_BORDERLESS` is set)
- `GFX_WIN_NOFOCUS` (64) - clicking the window does not give it keyboard focus
- `GFX_WIN_ALL` (127) - all flags are set.

For convenience, two special window types are pre-defined:

- `GFX_WIN_DESKTOP` = `GFX_WIN_BORDERLESS | GFX_WIN_FIXED | GFX_WIN_BOTTOM | GFX_WIN_POSITION` - desktop backgrounds and bottom-layer widgets
- `GFX_WIN_POPUP` = `GFX_WIN_BORDERLESS | GFX_WIN_FIXED | GFX_WIN_TOP | GFX_WIN_POSITION` - a popup menu or a tooltip

### Window Opacity

Windows are fully opaque by default. A client can request whole-window opacity from 0 (invisible) to 255 (opaque) with `GFX_EV_WM_OPACITY`; GFXD blends the window and its decoration with the scene below it. This changes only how the window is drawn: it remains in the stacking order and still receives input.

### Window Title

Window title is up to `GFX_WM_TITLE_MAX` bytes (without the terminating `null`), longer than what one event can hold, so it is sent in chunks, in order, one event each, the first with index 0:

```d
GfxEvent.reserved = index;
```

The last chunk should set `GFX_TITLE_LAST` flag:

```d
GfxEvent.reserved = index | GFX_TITLE_LAST;
```

Bytes of the chunk: little endian in [a, b, c, d] (`GFX_EV_WM_TITLE`: `GFX_WM_TITLE_CHUNK` bytes per event), or in [b, c, d] (`GFX_EV_WM_TASK_TITLE`, where a-field is the window ID: `GFX_WM_TASK_TITLE_CHUNK` bytes).

Bytes after the end of the title are 0. A title of n bytes needs max(1, ceil(n / chunk size)) chunks; the empty title is one chunk. The receiver puts the chunks together and takes the new title when the one with `GFX_TITLE_LAST` arrives. A chunk that does not follow the previous one (index 0 always starts a new title) throws away what was collected.

```
- GFX_WM_TITLE_MAX = 63;
- GFX_WM_TITLE_CHUNK = 16;              // bytes of title per GFX_EV_WM_TITLE
- GFX_WM_TASK_TITLE_CHUNK = 12;         // bytes of title per GFX_EV_WM_TASK_TITLE
- GFX_TITLE_LAST = 0x100;               // GfxEvent.reserved: this is the last chunk
- GFX_TITLE_INDEX_MASK = 0xFF;          // GfxEvent.reserved: the chunk number
```

### Task State Flags

`GfxEvent.c` field of `GFX_EV_WM_TASK_STATE` event holds the following flags:

- `GFX_TASK_MINIMIZED` (1) - window is minimized
- `GFX_TASK_FOCUSED` (2) - window is focused

### Other Types

```d
struct GfxRect
{
    int x, y, w, h;
}
```

### Protocol Functions

`int ugfxInfo(GfxInfo* info)`

Gets the kernel graphics info (screen size; whether a graphics server is running). Returns 0 on success.

`int ugfxPoll(GfxEvent* ev, long timeoutMs)`

Next event for this program (the server's events, if it is the server). Waits up to `timeoutMs` milliseconds: 0 = do not wait, negative = wait for as long as it takes. Returns 1 if `ev` was filled in, 0 on timeout, -1 on error.

`int ugfxSend(uint surface, const(GfxEvent)* ev)`

Sends an event. From a client: to the server (type must be >= GFX_EV_USER; `surface` is one of yours or 0). From the server: to the owner of `surface` (any type). Returns 0 on success.

`int ugfxSurfaceCreate(GfxSurfaceDesc* desc)`

Creates a drawable area: fill in `width` and `height`; on success `id`, `stride` and `pixels` are set and 0 is returned. The pixels start out black (0).

`int ugfxSurfaceCreateWithFlags(GfxSurfaceDesc* desc, uint flags)`

Creates a drawable area with creation flags. `GFX_SURFACE_CREATE_HIDDEN` keeps a new window out of rendering and input until the client shows it. `GFX_EV_SURFACE_NEW.reserved` carries the creation flags, including when GFXD starts after the surface exists.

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

## Helper Functions

`bool windowCreate(Window* win, uint width, uint height)`

Creates a hidden window of `width` x `height` pixels. It stays out of rendering, input, and the taskbar until shown. The first `windowCommit()` or `windowCommitRect()` shows it automatically, after the client has initialized its contents and properties. Returns `false` if the surface could not be created.

`void windowShow(Window* win)`

Shows the window with its current contents, hints, and position.

`void windowHide(Window* win)`

Hides the window without destroying its surface or contents.

`void windowSetHints(Window* win, uint flags, int x, int y)`

Asks the window manager to treat the window in a special way: `flags` is a combination of `GFX_WIN_*` (0 = an ordinary window again). With `GFX_WIN_POSITION` the window is put at x, y on the screen (its top left drawable pixel); without it x and y are ignored and the window stays where it is.

`GFX_WIN_NOFOCUS` prevents clicks from giving a window keyboard focus. A desktop taskbar uses it on a separate top-layer surface. GFXD sends task-state reset and update events to the desktop window; sending `GFX_EV_WM_TASK_ACTION` from a desktop-owned surface activates the requested window, or minimizes it when it already has focus. Minimization is handled entirely by GFXD; the kernel does not suspend the application.

`void windowSetTitle(Window* win, const(char)[] title)`

Sets the name shown on the desktop taskbar. GFXD keeps up to 63 bytes per window and sends the title to the desktop manager; the window library retains it and resends it when a graphics server starts. If no title is set, the taskbar falls back to the owner task ID.

`void windowSetPosition(Window* win, int x, int y)`

Moves a window that has the `GFX_WIN_POSITION` hint (or gives it one) to x, y on the screen.

`void windowSetOpacity(Window* win, ubyte opacity)`

Sets whole-window opacity from 0 (transparent) to 255 (opaque). The default is 255; the setting is retained and resent when a graphics server starts.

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
