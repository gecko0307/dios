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
module user.desktop.src.taskbar;

import ulib.gfx;
import config;

enum TaskbarAction
{
    none,
    menu,
    terminal,
    blackboard
}

private struct TaskbarIcon
{
    uint sourceX;
    TaskbarAction action;
}

private immutable TaskbarIcon[] icons =
[
    TaskbarIcon(0, TaskbarAction.menu),
    TaskbarIcon(iconSize, TaskbarAction.terminal),
    TaskbarIcon(iconSize * 2, TaskbarAction.blackboard)
];

struct Taskbar
{
    uint sourceWidth;
    uint sourceHeight;
    uint[] pixels;
    int y;
    int hovered = -1;
}

void taskbarInit(Taskbar* bar, ImageBGRA* image)
{
    bar.sourceWidth = image.width;
    bar.sourceHeight = image.height;
    bar.pixels = (cast(uint*)image.data.ptr)[0..image.data.length / uint.sizeof];
    bar.hovered = -1;
}

private bool iconAvailable(Taskbar* bar, const(TaskbarIcon)* icon)
{
    return bar.pixels.length != 0 &&
        icon.sourceX <= bar.sourceWidth &&
        iconSize <= bar.sourceWidth - icon.sourceX &&
        iconSize <= bar.sourceHeight;
}

private void drawIcon(Taskbar* bar, Canvas* canvas, const(TaskbarIcon)* icon, int x)
{
    for (uint py = 0; py < iconSize; py++)
    for (uint px = 0; px < iconSize; px++)
    {
        uint color = bar.pixels[py * bar.sourceWidth + icon.sourceX + px];
        canvas.setPixel(x + cast(int)px, bar.y + cast(int)py, color);
    }
}

void taskbarDraw(Taskbar* bar, Canvas* canvas)
{
    bar.y = canvas.height - cast(int)taskbarHeight;
    if (bar.y < 0)
        bar.y = 0;

    int height = canvas.height - bar.y;
    canvas.fillRect(0, bar.y, canvas.width, height, taskbarColor);

    foreach (i, ref icon; icons)
    {
        if (!iconAvailable(bar, &icon))
            continue;

        int x = cast(int)(i * iconSize);
        drawIcon(bar, canvas, &icon, x);
        if (bar.hovered == cast(int)i)
            canvas.rect(x + 1, bar.y + 1, cast(int)iconSize - 2, cast(int)iconSize - 2, taskbarHoverColor);
    }
}

private int taskbarIconAt(Taskbar* bar, int x, int y)
{
    if (y < bar.y || y >= bar.y + cast(int)iconSize || x < 0)
        return -1;

    uint index = cast(uint)x / iconSize;
    if (index >= icons.length || !iconAvailable(bar, &icons[index]))
        return -1;

    return cast(int)index;
}

bool taskbarUpdateHover(Taskbar* bar, int x, int y)
{
    int hovered = taskbarIconAt(bar, x, y);
    if (hovered == bar.hovered)
        return false;

    bar.hovered = hovered;
    return true;
}

TaskbarAction taskbarActionAt(Taskbar* bar, int x, int y)
{
    int index = taskbarIconAt(bar, x, y);
    return index < 0 ? TaskbarAction.none : icons[index].action;
}
