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
module menu;

import ulib.gfx;
import config;

enum MenuAction
{
    none,
    shutdown,
    reboot,
    terminal,
    fsbrowser,
    blackboard,
    imageViewer,
    clock,
    minigl
}

private struct MenuEntry
{
    const(char)[] label;
    MenuAction action;
}

private __gshared immutable(MenuEntry)[] entries =
[
    MenuEntry("Terminal", MenuAction.terminal),
    MenuEntry("FS Browser", MenuAction.fsbrowser),
    MenuEntry("Blackboard", MenuAction.blackboard),
    MenuEntry("Image Viewer", MenuAction.imageViewer),
    MenuEntry("Clock", MenuAction.clock),
    MenuEntry("MiniGL", MenuAction.minigl),
    MenuEntry("Reboot", MenuAction.reboot),
    MenuEntry("Shutdown", MenuAction.shutdown)
];

struct AppMenu
{
    Window window;
    TextFont* font;
    int hovered = -1;
    bool mouseDown;
}

private int menuHeight()
{
    return headerHeight + cast(int)entries.length * rowHeight + 2;
}

private bool menuDraw(AppMenu* menu)
{
    Canvas* canvas = &menu.window.canvas;
    canvas.clear(menuBackground);
    canvas.fillRect(1, 1, canvas.width - 2, headerHeight - 1, menuHeader);
    if (!textDraw(menu.font, canvas, "Applications", 12,
                  (headerHeight - textLineHeight) / 2, menuText))
        return false;

    textSetHeight(16, 16);

    foreach (i, ref entry; entries)
    {
        int y = headerHeight + cast(int)i * rowHeight;
        if (menu.hovered == cast(int)i)
            canvas.fillRect(1, y, canvas.width - 2, rowHeight, menuHover);
        if (!textDraw(menu.font, canvas, entry.label, 12,
                      y + (rowHeight - textLineHeight) / 2, menuText))
            return false;
    }

    canvas.rect(0, 0, canvas.width, canvas.height, menuBorder);
    return true;
}

bool menuIsOpen(AppMenu* menu)
{
    return menu.window.id != 0;
}

bool menuOpen(AppMenu* menu, TextFont* font, uint screenWidth, uint screenHeight, int anchorX, int anchorY)
{
    if (font is null || screenWidth == 0 || screenHeight == 0)
        return false;

    uint width = screenWidth < menuWidth ? screenWidth : menuWidth;
    uint desiredHeight = cast(uint)menuHeight();
    uint height = screenHeight < desiredHeight ? screenHeight : desiredHeight;
    int x = anchorX;
    int y = anchorY - cast(int)height;
    if (x < 0)
        x = 0;
    if (x + cast(int)width > cast(int)screenWidth)
        x = cast(int)screenWidth - cast(int)width;
    if (y < 0)
        y = 0;

    if (!windowCreatePopup(&menu.window, width, height, x, y))
        return false;

    if (menuOpacity < 255)
        windowSetOpacity(&menu.window, menuOpacity);

    menu.font = font;
    menu.hovered = -1;
    menu.mouseDown = false;
    if (!menuDraw(menu))
    {
        menuClose(menu);
        return false;
    }
    windowCommit(&menu.window);
    return true;
}

void menuClose(AppMenu* menu)
{
    if (menu.window.id != 0)
        windowClose(&menu.window);
    menu.font = null;
    menu.hovered = -1;
    menu.mouseDown = false;
}

private int menuEntryAt(AppMenu* menu, int x, int y)
{
    if (x < 0 || x >= menu.window.canvas.width ||
        y < headerHeight || y >= headerHeight + cast(int)entries.length * rowHeight)
        return -1;

    return (y - headerHeight) / rowHeight;
}

bool menuHandleMouse(AppMenu* menu, int x, int y, int buttons, MenuAction* action)
{
    if (action is null)
        return false;
    *action = MenuAction.none;
    if (!menuIsOpen(menu))
        return true;

    int hovered = menuEntryAt(menu, x, y);
    if (hovered != menu.hovered)
    {
        menu.hovered = hovered;
        if (!menuDraw(menu))
            return false;
        windowCommit(&menu.window);
    }

    if ((buttons & GFX_BTN_LEFT) != 0)
    {
        menu.mouseDown = true;
        return true;
    }

    if (!menu.mouseDown)
        return true;

    menu.mouseDown = false;
    if (hovered >= 0)
        *action = entries[hovered].action;
    return true;
}
