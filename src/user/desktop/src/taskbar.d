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
module taskbar;

import ulib.gfx;
import ulib.sys.dios;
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
    TaskbarIcon(iconSize, TaskbarAction.terminal)
];

private struct TaskbarTask
{
    uint id;
    uint owner;
    int state;
    char[GFX_WM_TITLE_MAX + 1] title;
    char[GFX_WM_TASK_TITLE_BUF] titleNew;   // a title that is arriving in chunks (GFX_EV_WM_TASK_TITLE), not complete yet
    uint titleNext;                         // the chunk that is expected next
}

struct Taskbar
{
    uint sourceWidth;
    uint sourceHeight;
    uint[] pixels;
    int y;
    int height;
    int width;
    int hovered = -1;
    uint hoveredTask;
    TaskbarTask[32] tasks;
    uint taskCount;
    UDateTime clock;
}

void taskbarInit(Taskbar* bar, ImageBGRA* image)
{
    bar.sourceWidth = image.width;
    bar.sourceHeight = image.height;
    bar.pixels = (cast(uint*)image.data.ptr)[0..image.data.length / uint.sizeof];
    bar.hovered = -1;
    bar.hoveredTask = 0;
    bar.taskCount = 0;
    udatetime(&bar.clock, true);
}

bool taskbarUpdateClock(Taskbar* bar)
{
    UDateTime now;
    udatetime(&now, true);
    if (bar.clock.year == now.year &&
        bar.clock.month == now.month &&
        bar.clock.day == now.day &&
        bar.clock.hour == now.hour &&
        bar.clock.minute == now.minute)
        return false;

    bar.clock = now;
    return true;
}

private bool iconAvailable(Taskbar* bar, const(TaskbarIcon)* icon)
{
    return bar.pixels.length != 0 &&
        icon.sourceX <= bar.sourceWidth &&
        iconSize <= bar.sourceWidth - icon.sourceX &&
        iconSize <= bar.sourceHeight;
}

private void drawIcon(Taskbar* bar, Canvas* canvas, const(TaskbarIcon)* icon, int x, int y = 0)
{
    for (uint py = 0; py < iconSize; py++)
    for (uint px = 0; px < iconSize; px++)
    {
        int dstx = x + cast(int)px;
        int dsty = y + cast(int)py;
        uint pix = bar.pixels[py * bar.sourceWidth + icon.sourceX + px];
        //canvas.setPixel(x + cast(int)px, bar.y + cast(int)py, color);
        
        uint dst = canvas.getPixel(dstx, dsty);
        uint a = pix >> 24;
        if (a == 0)
            continue;
        uint color = (a == 255) ? (pix & 0x00FFFFFF) : blendCursorPixel(pix, dst);
        canvas.setPixel(dstx, dsty, color);
    }
}

// Alpha blending of an image pixel (0xAARRGGBB, straight alpha) over a screen pixel.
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

private int taskButtonWidth(const(Taskbar)* bar)
{
    int start = cast(int)(icons.length * iconSize);
    int available = bar.width - start - taskbarClockWidth;
    if (available <= 0 || bar.taskCount == 0)
        return 0;

    int width = available / cast(int)bar.taskCount;
    return width > 180 ? 180 : width;
}

private bool drawTaskLabel(TextFont* font, Canvas* canvas, const(TaskbarTask)* task, int x, int y, int width, int height)
{
    if (font is null || width < 13)
        return true;

    int availableWidth = width - 12;
    uint titleLength = 0;
    while (titleLength < task.title.length && task.title[titleLength] != 0)
        titleLength++;
    if (titleLength != 0)
    {
        uint maxLength = titleLength;
        if (maxLength > taskbarTitleMaxChars)
            maxLength = taskbarTitleMaxChars;
        int labelY = y + (height - textLineHeight) / 2;
        if (titleLength <= maxLength &&
            textMeasure(font, task.title[0..titleLength]) <= availableWidth)
        {
            return textDraw(font, canvas, task.title[0..titleLength], x + 6,
                            labelY, 0x00FFFFFF);
        }

        char[taskbarTitleMaxChars + 1] shortTitle;
        uint maxKeep = maxLength > 3 ? maxLength - 3 : 0;
        uint bestKeep = 0;
        for (uint keep = 0; keep <= maxKeep; keep++)
        {
            for (uint i = 0; i < keep; i++)
                shortTitle[i] = task.title[i];
            uint n = keep;
            shortTitle[n++] = '.';
            shortTitle[n++] = '.';
            shortTitle[n++] = '.';
            if (textMeasure(font, shortTitle[0..n]) <= availableWidth)
                bestKeep = keep;
        }
        if (bestKeep != 0 || textMeasure(font, "...") <= availableWidth)
        {
            for (uint i = 0; i < bestKeep; i++)
                shortTitle[i] = task.title[i];
            uint n = bestKeep;
            shortTitle[n++] = '.';
            shortTitle[n++] = '.';
            shortTitle[n++] = '.';
            return textDraw(font, canvas, shortTitle[0..n], x + 6,
                            labelY, 0x00FFFFFF);
        }

        uint bestLength = 0;
        for (uint n = 1; n <= maxLength; n++)
        {
            if (textMeasure(font, task.title[0..n]) <= availableWidth)
                bestLength = n;
        }
        return bestLength == 0 ||
            textDraw(font, canvas, task.title[0..bestLength], x + 6,
                     labelY, 0x00FFFFFF);
    }

    char[10] digits;
    uint owner = task.owner;
    uint count = 0;
    do
    {
        digits[count++] = cast(char)('0' + owner % 10);
        owner /= 10;
    }
    while (owner != 0 && count < digits.length);

    char[10] label;
    for (uint i = 0; i < count; i++)
        label[i] = digits[count - 1 - i];
    uint shown = 0;
    for (uint n = 1; n <= count; n++)
    {
        if (textMeasure(font, label[0..n]) <= availableWidth)
            shown = n;
    }
    return shown == 0 ||
        textDraw(font, canvas, label[0..shown], x + 6,
                 y + (height - textLineHeight) / 2, 0x00FFFFFF);
}

private bool drawClock(const(Taskbar)* bar, Canvas* canvas, TextFont* font)
{
    if (font is null)
        return true;

    char[5] timeLabel;
    timeLabel[0] = cast(char)('0' + bar.clock.hour / 10);
    timeLabel[1] = cast(char)('0' + bar.clock.hour % 10);
    timeLabel[2] = ':';
    timeLabel[3] = cast(char)('0' + bar.clock.minute / 10);
    timeLabel[4] = cast(char)('0' + bar.clock.minute % 10);

    char[10] dateLabel;
    dateLabel[0] = cast(char)('0' + bar.clock.day / 10);
    dateLabel[1] = cast(char)('0' + bar.clock.day % 10);
    dateLabel[2] = '.';
    dateLabel[3] = cast(char)('0' + bar.clock.month / 10);
    dateLabel[4] = cast(char)('0' + bar.clock.month % 10);
    dateLabel[5] = '.';
    dateLabel[6] = cast(char)('0' + bar.clock.year / 1000);
    dateLabel[7] = cast(char)('0' + (bar.clock.year / 100) % 10);
    dateLabel[8] = cast(char)('0' + (bar.clock.year / 10) % 10);
    dateLabel[9] = cast(char)('0' + bar.clock.year % 10);

    int top = (bar.height - 2 * textLineHeight) / 2;
    if (top < 0)
        top = 0;
    int right = bar.width - 10;
    int timeX = right - textMeasure(font, timeLabel[]);
    int dateX = right - textMeasure(font, dateLabel[]);
    return textDraw(font, canvas, timeLabel[], timeX, top, 0x00FFFFFF) &&
        textDraw(font, canvas, dateLabel[], dateX, top + textLineHeight, 0x00FFFFFF);
}

bool taskbarDraw(Taskbar* bar, Canvas* canvas, TextFont* font)
{
    textSetHeight(16, 16);
    
    bar.y = 0;
    bar.height = canvas.height;
    bar.width = canvas.width;
    canvas.fillRect(0, bar.y, canvas.width, bar.height, taskbarColor);

    foreach (i, ref icon; icons)
    {
        if (!iconAvailable(bar, &icon))
            continue;

        int x = cast(int)(i * iconSize);
        if (bar.hovered == cast(int)i)
            canvas.fillRect(x, bar.y, cast(int)iconSize, cast(int)iconSize, taskbarIconHoverColor);
        drawIcon(bar, canvas, &icon, x);
    }
    
    uint halfGap = taskbarTaskGap / 2;

    int buttonWidth = taskButtonWidth(bar);
    int buttonHeight = bar.height < cast(int)iconSize ? bar.height : cast(int)iconSize;
    int start = cast(int)(icons.length * iconSize) + halfGap;
    for (uint i = 0; i < bar.taskCount && buttonWidth > 0; i++)
    {
        TaskbarTask* task = &bar.tasks[i];
        int x = start + cast(int)i * buttonWidth;
        uint color = taskbarTaskColor;
        if ((task.state & GFX_TASK_MINIMIZED) != 0)
            color = taskbarTaskMinimizedColor;
        else if ((task.state & GFX_TASK_FOCUSED) != 0)
            color = taskbarTaskFocusedColor;
        if (bar.hoveredTask == task.id)
            color = taskbarTaskHoverColor;

        // Task background
        if (buttonWidth >= 4 && buttonHeight >= 6)
        {
            canvas.fillRect(
                x + 2, bar.y,
                buttonWidth - halfGap, buttonHeight - taskbarTaskUnderlineHeight, color);
            canvas.fillRect(
                x + 2, bar.y + buttonHeight - taskbarTaskUnderlineHeight,
                buttonWidth - halfGap, taskbarTaskUnderlineHeight, taskbarTaskUnderlineColor);
        }
        
        if (!drawTaskLabel(font, canvas, task, x + 8, bar.y, buttonWidth, buttonHeight))
            return false;
    }
    return drawClock(bar, canvas, font);
}

private int taskbarIconAt(Taskbar* bar, int x, int y)
{
    if (y < bar.y || y >= bar.y + cast(int)iconSize || y >= bar.y + bar.height || x < 0)
        return -1;

    uint index = cast(uint)x / iconSize;
    if (index >= icons.length || !iconAvailable(bar, &icons[index]))
        return -1;

    return cast(int)index;
}

bool taskbarUpdateHover(Taskbar* bar, int x, int y)
{
    int hovered = taskbarIconAt(bar, x, y);
    uint hoveredTask = taskbarTaskAt(bar, x, y);
    if (hovered == bar.hovered && hoveredTask == bar.hoveredTask)
        return false;

    bar.hovered = hovered;
    bar.hoveredTask = hoveredTask;
    return true;
}

TaskbarAction taskbarActionAt(Taskbar* bar, int x, int y)
{
    int index = taskbarIconAt(bar, x, y);
    return index < 0 ? TaskbarAction.none : icons[index].action;
}

uint taskbarTaskAt(Taskbar* bar, int x, int y)
{
    if (taskbarIconAt(bar, x, y) >= 0 || y < bar.y ||
        y >= bar.y + bar.height || x < cast(int)(icons.length * iconSize))
        return 0;

    int buttonWidth = taskButtonWidth(bar);
    if (buttonWidth <= 0)
        return 0;
    uint index = cast(uint)(x - cast(int)(icons.length * iconSize)) / cast(uint)buttonWidth;
    return index < bar.taskCount ? bar.tasks[index].id : 0;
}

bool taskbarResetTasks(Taskbar* bar)
{
    if (bar.taskCount == 0)
        return false;
    bar.taskCount = 0;
    bar.hoveredTask = 0;
    return true;
}

bool taskbarSetTask(Taskbar* bar, uint id, uint owner, int state, bool present)
{
    uint index = 0;
    while (index < bar.taskCount && bar.tasks[index].id != id)
        index++;

    if (!present)
    {
        if (index == bar.taskCount)
            return false;
        for (uint i = index + 1; i < bar.taskCount; i++)
            bar.tasks[i - 1] = bar.tasks[i];
        bar.taskCount--;
        if (bar.hoveredTask == id)
            bar.hoveredTask = 0;
        return true;
    }

    bool added = index == bar.taskCount;
    if (added)
    {
        if (bar.taskCount == bar.tasks.length)
            return false;
        bar.taskCount++;
        bar.tasks[index].title[] = 0;
        bar.tasks[index].titleNew[] = 0;
        bar.tasks[index].titleNext = 0;
    }
    TaskbarTask* task = &bar.tasks[index];
    if (!added && task.owner == owner && task.state == state)
        return false;
    task.id = id;
    task.owner = owner;
    task.state = state;
    return true;
}

/// A chunk of a window title (GFX_EV_WM_TASK_TITLE, see "Window titles" in ulib.gfx.proto). The chunks are put
/// together; true if the last one arrived and the title is not the one the task had.
bool taskbarSetTaskTitle(Taskbar* bar, const(GfxEvent)* ev)
{
    uint id = cast(uint)ev.a;
    uint index = 0;
    while (index < bar.taskCount && bar.tasks[index].id != id)
        index++;
    if (index == bar.taskCount)
        return false;
    TaskbarTask* task = &bar.tasks[index];

    uint chunk = ev.reserved & GFX_TITLE_INDEX_MASK;
    bool last = (ev.reserved & GFX_TITLE_LAST) != 0;
    if (chunk == 0)
    {
        task.titleNew[] = 0;                // a new title starts
        task.titleNext = 0;
    }
    if (chunk != task.titleNext || (chunk + 1) * GFX_WM_TASK_TITLE_CHUNK > task.titleNew.length)
    {
        task.titleNext = 0;                 // a chunk got lost: keep the title we have
        return false;
    }

    uint[3] words;
    words[0] = cast(uint)ev.b;
    words[1] = cast(uint)ev.c;
    words[2] = cast(uint)ev.d;
    for (uint i = 0; i < GFX_WM_TASK_TITLE_CHUNK; i++)
        task.titleNew[chunk * GFX_WM_TASK_TITLE_CHUNK + i] = cast(char)((words[i / 4] >> ((i % 4) * 8)) & 0xFF);
    task.titleNext = chunk + 1;
    if (!last)
        return false;
    task.titleNext = 0;

    char[GFX_WM_TITLE_MAX + 1] title;
    uint n = 0;
    while (n < GFX_WM_TITLE_MAX && task.titleNew[n] != 0)
    {
        title[n] = task.titleNew[n];
        n++;
    }
    while (n < title.length)
        title[n++] = 0;

    bool changed = false;
    for (uint i = 0; i < title.length; i++)
    {
        if (task.title[i] != title[i])
            changed = true;
        task.title[i] = title[i];
    }
    return changed;
}
