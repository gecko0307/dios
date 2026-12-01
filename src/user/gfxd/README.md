# GFXD - DIOS Graphics Server

GFXD is a graphics server and a window manager that allows other applications to draw graphics.

GFXD is a userspace program that is provided to the kernel as a binary module via Limine (see `limine.conf`). It must be present as `cdroot/user/gfxd.elf` before building the ISO image.

## Usage

Start the graphics mode from the kernel shell with `gfx start` (or `run gfxd &`). `Ctrl+F1` switches back to the shell, `Ctrl+F2` back to the server, `Ctrl+Q` ends it politely, `Ctrl+F3` kills it (those hotkeys are handled by the kernel).

## Window hints (desktop shells)

An application can ask the window manager to treat its window specially by sending `GFX_EV_WM_HINTS` (flags `GFX_WIN_*`, see `ulib/gfx/proto.d`). From `ulib.gfx.window`:

| Flag | Effect |
|---|---|
| `GFX_WIN_BORDERLESS` | no frame, title bar or close button; the window is just its drawable area |
| `GFX_WIN_FIXED` | the user cannot move it |
| `GFX_WIN_BOTTOM` | always below all other windows; clicking it never raises it above them, and it does not take the keyboard when it appears |
| `GFX_WIN_POSITION` | put the drawable area at a given screen position |
| `GFX_WIN_TOP` | always above all other windows (popup menus, tooltips) |
| `GFX_WIN_RESIZABLE` | the user can resize it by dragging its edges and corners (see below) |
| `GFX_WIN_NOFOCUS` | clicking the window does not give it keyboard focus |

`GFX_WIN_DESKTOP` combines `BORDERLESS`, `FIXED`, `BOTTOM` and `POSITION`. The flags are independent, so e.g. `BORDERLESS` alone gives a plain undecorated normal window.

```d
GfxInfo info;
ugfxInfo(&info);

Window background;
windowCreateDesktop(&background, info.width, info.height, 0, 0);
// Draw the background here. A taskbar uses a separate top-layer, no-focus window.
```

`windowSetHints()` / `windowSetPosition()` change the hints of an open window. Hints are requests handled by the server: the client library re-sends them whenever a server (re)starts, so a desktop program may be started before `gfx start`, but it must keep calling `windowPoll()`.

Bottom windows form their own layer: among themselves they stack normally (a click raises one over the other bottom windows). Mouse clicks on a bottom window are delivered to it like for any window. A taskbar that must stay visible above applications should use a separate `GFX_WIN_TOP | GFX_WIN_NOFOCUS` surface; task state and activate/minimize requests use `GFX_EV_WM_TASK_STATE`, `GFX_EV_WM_TASK_RESET` and `GFX_EV_WM_TASK_ACTION`.

## Resizing

A window can be resized by the user (drag an edge or a corner of the frame) if its program asks for it, and by the program itself at any time. Windows are not resizable by default, so existing programs are not affected.

```d
Window win;
windowCreate(&win, 640, 480);
windowSetResizable(&win, true);
windowSetSizeLimits(&win, 200, 100, 0, 0);      // optional: min width, min height, max width, max height (0 = none)

// ... in the event loop
GfxEvent ev;
while (windowPoll(&win, &ev, 16))
{
    if (ev.type == GFX_EV_RESIZE)
    {
        // win.canvas already has the new size: ev.a x ev.b (and new pixels; do not keep pointers to the old ones)
        relayout(ev.a, ev.b);
        redraw = true;
    }
}
```

The program itself can call `windowResize(&win, w, h)` (it returns `false` if that did not work). The window keeps its top left drawable pixel where it is; the old picture stays in the top left corner of the new canvas until the program draws again.

### How it works

A surface has a fixed size, so resizing replaces it:

1. The client makes a new surface and says which one it replaces (`GfxSurfaceDesc.replaces`). The kernel passes that on to GFXD: `GFX_EV_SURFACE_NEW` with `d` = the old id.
2. The client copies the picture over, commits the new surface and destroys the old one (`windowResize()` does all of this).
3. GFXD keeps showing the old surface until the new one is committed, then switches the window to it (same place in the stacking order, same focus, no flicker) and lets go of the old one.

When the user drags, GFXD sends the client `GFX_EV_RESIZE` (`a`, `b` = wanted size) and the client answers with the steps above; `windowPoll()` does that by itself and hands the event to the program afterwards so that it can redraw. There is at most one request in flight per window: if the client is slow, GFXD remembers the latest size the user asked for and sends it when the client has answered, so the window follows the mouse as fast as the program can redraw. Dragging the left or top edge keeps the right or bottom edge in place.

A client may answer with another size than it was asked for (a terminal that rounds to whole characters calls `windowResize()` itself in its `GFX_EV_RESIZE` handler), or refuse (`windowPoll()` does that if the surface cannot be created); the window gets what it made.

Handles are the frame's outline and border plus `WM_GRIP_OUT` pixels outside of it, in `wm.d`. Windows with `GFX_WIN_FIXED` can only be resized from the right and bottom edges, since the others would move them. Borderless windows (desktop shells) have no handles but can still call `windowResize()`.

The kernel must support surface replacement (`GFX_INFO_RESIZE` in `ugfxInfo()`); GFXD checks this and disables resizing with a message if it is run on an older kernel.

### Resize cursors

Optional pictures for the mouse cursor over a resize handle and while dragging one: 32 bit TGAs with alpha, like `cursor.tga`, in `/etc/gfxd/`:

| File | Edges |
|---|---|
| `cursor-ew.tga` | left, right |
| `cursor-ns.tga` | top, bottom |
| `cursor-nwse.tga` | top left, bottom right (arrow along `\`) |
| `cursor-nesw.tga` | top right, bottom left (arrow along `/`) |

The point that counts is the middle of the picture (the arrow in `cursor.tga` has it in the top left pixel). Any file that is missing is replaced by the arrow.
