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
module user.clock.src.main;

import ulib.sys.dios;
import ulib.gfx;

// Icon
import ldc.attributes: section;
private enum _iconData = cast(immutable(ubyte)[]) import("icon.tga");
@(section(".icon"))
immutable ubyte[_iconData.length] embeddedIcon = _iconData;

enum uint windowWidth = 370;
enum uint windowHeight = 150;
enum int digitWidth = 38;
enum int digitHeight = 72;
enum int segmentThickness = 7;

enum uint COLOR_BACKGROUND = 0x001E2D48;
enum uint COLOR_ACCENT = 0x0080A0C0;
enum uint COLOR_DIM = 0x00304058;

private enum uint SEG_A = 1 << 0;
private enum uint SEG_B = 1 << 1;
private enum uint SEG_C = 1 << 2;
private enum uint SEG_D = 1 << 3;
private enum uint SEG_E = 1 << 4;
private enum uint SEG_F = 1 << 5;
private enum uint SEG_G = 1 << 6;

private immutable uint[10] digitSegments =
[
    SEG_A | SEG_B | SEG_C | SEG_D | SEG_E | SEG_F,
    SEG_B | SEG_C,
    SEG_A | SEG_B | SEG_D | SEG_E | SEG_G,
    SEG_A | SEG_B | SEG_C | SEG_D | SEG_G,
    SEG_B | SEG_C | SEG_F | SEG_G,
    SEG_A | SEG_C | SEG_D | SEG_F | SEG_G,
    SEG_A | SEG_C | SEG_D | SEG_E | SEG_F | SEG_G,
    SEG_A | SEG_B | SEG_C,
    SEG_A | SEG_B | SEG_C | SEG_D | SEG_E | SEG_F | SEG_G,
    SEG_A | SEG_B | SEG_C | SEG_D | SEG_F | SEG_G
];

private void drawSegment(Canvas* canvas, int x, int y, int width, int height, bool active)
{
    canvas.fillRect(x, y, width, height, active ? COLOR_ACCENT : COLOR_DIM);
}

private void drawDigit(Canvas* canvas, int x, int y, int digit)
{
    uint mask = digitSegments[digit];
    int verticalHeight = (digitHeight - 3 * segmentThickness) / 2;
    int middleY = y + segmentThickness + verticalHeight;
    int lowerY = y + 2 * segmentThickness + verticalHeight;
    int lowerWidth = digitWidth - 2 * segmentThickness;

    drawSegment(canvas, x + segmentThickness, y, lowerWidth, segmentThickness, (mask & SEG_A) != 0);
    drawSegment(canvas, x + digitWidth - segmentThickness, y + segmentThickness,
        segmentThickness, verticalHeight, (mask & SEG_B) != 0);
    drawSegment(canvas, x + digitWidth - segmentThickness, lowerY,
        segmentThickness, verticalHeight, (mask & SEG_C) != 0);
    drawSegment(canvas, x + segmentThickness, y + digitHeight - segmentThickness,
        lowerWidth, segmentThickness, (mask & SEG_D) != 0);
    drawSegment(canvas, x, lowerY, segmentThickness, verticalHeight, (mask & SEG_E) != 0);
    drawSegment(canvas, x, y + segmentThickness, segmentThickness, verticalHeight, (mask & SEG_F) != 0);
    drawSegment(canvas, x + segmentThickness, middleY, lowerWidth, segmentThickness, (mask & SEG_G) != 0);
}

private void drawClock(Canvas* canvas, UDateTime* time)
{
    canvas.clear(COLOR_BACKGROUND);
    canvas.rect(9, 9, canvas.width - 18, canvas.height - 18, COLOR_DIM);

    int y = 39;
    int groupX = 20;
    drawDigit(canvas, groupX, y, time.hour / 10);
    drawDigit(canvas, groupX + 44, y, time.hour % 10);
    canvas.fillRect(117, y + 20, 8, 8, COLOR_ACCENT);
    canvas.fillRect(117, y + 47, 8, 8, COLOR_ACCENT);

    groupX = 142;
    drawDigit(canvas, groupX, y, time.minute / 10);
    drawDigit(canvas, groupX + 44, y, time.minute % 10);
    canvas.fillRect(239, y + 20, 8, 8, COLOR_ACCENT);
    canvas.fillRect(239, y + 47, 8, 8, COLOR_ACCENT);

    groupX = 264;
    drawDigit(canvas, groupX, y, time.second / 10);
    drawDigit(canvas, groupX + 44, y, time.second % 10);
}

private bool timeChanged(UDateTime* a, UDateTime* b)
{
    return a.hour != b.hour || a.minute != b.minute || a.second != b.second;
}

int main(string[] args)
{
    Window window;
    if (!windowCreate(&window, windowWidth, windowHeight))
    {
        uprintf("clock: could not create a window\n");
        return 1;
    }
    windowSetTitle(&window, "Clock");

    GfxInfo gfxInfo;
    if (ugfxInfo(&gfxInfo) == 0)
    {
        int x = (cast(int)gfxInfo.width - cast(int)windowWidth) / 2;
        int y = (cast(int)gfxInfo.height - cast(int)windowHeight) / 2;
        if (x < 0)
            x = 0;
        if (y < 0)
            y = 0;
        windowSetPosition(&window, x, y);
    }

    if (!window.serverRunning)
        uprintf("clock: no graphics server running\n");

    UDateTime previous;
    udatetime(&previous, true);
    drawClock(&window.canvas, &previous);
    windowCommit(&window);

    bool running = true;
    while (running)
    {
        GfxEvent event;
        bool got = windowPoll(&window, &event, 250);
        while (got)
        {
            if (event.type == GFX_EV_CLOSE ||
                (event.type == GFX_EV_KEY && event.b == 27))
                running = false;
            got = windowPoll(&window, &event, 0);
        }

        if (!running)
            break;

        UDateTime current;
        udatetime(&current, true);
        if (timeChanged(&previous, &current))
        {
            previous = current;
            drawClock(&window.canvas, &current);
            windowCommit(&window);
        }
    }

    windowClose(&window);
    return 0;
}
