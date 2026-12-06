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
module toast;

import ulib.gfx;
import ulib.sys.dios.syscall;
import config;

struct DesktopToast
{
    Window window;
    ulong shownAt;
    ulong duration;
    ulong expiresAt;
    ubyte opacity;
    bool leftMouseDown;
}

private const(char)[] fitText(TextFont* font, const(char)[] text, int width)
{
    size_t end = 0;
    while (end < text.length)
    {
        size_t next = end + 1;
        ubyte first = cast(ubyte)text[end];
        if ((first & 0xE0) == 0xC0)
            next = end + 2;
        else if ((first & 0xF0) == 0xE0)
            next = end + 3;
        else if ((first & 0xF8) == 0xF0)
            next = end + 4;
        if (next > text.length || textMeasure(font, text[0 .. next]) > width)
            break;
        end = next;
    }
    return text[0 .. end];
}

bool toastShow(DesktopToast* toast, TextFont* font, const(GfxInfo)* info,
    const(char)[] title, const(char)[] content)
{
    if (toast.window.id == 0)
    {
        uint width = info.width < toastMaxWidth ? info.width : toastMaxWidth;
        uint height = info.height < toastHeight ? info.height : toastHeight;
        if (width == 0 || height == 0 || !windowCreate(&toast.window, width, height))
            return false;

        int x = cast(int)(info.width - width - 16);
        int y = cast(int)(info.height - taskbarHeight - height - 16);
        if (cast(uint)y + height > info.height)
            y = cast(int)(info.height - height);
        windowSetHints(&toast.window,
            GFX_WIN_BORDERLESS | GFX_WIN_FIXED | GFX_WIN_TOP |
            GFX_WIN_POSITION | GFX_WIN_NOFOCUS, x, y);
    }

    Canvas* canvas = &toast.window.canvas;
    canvas.fillRect(0, 0, canvas.width, canvas.height, toastColor);

    textSetHeight(16, 16);
    int textWidth = canvas.width - 24;
    if (textWidth < 0)
        textWidth = 0;
    const(char)[] shownTitle = fitText(font, title, textWidth);
    const(char)[] shownContent = fitText(font, content, textWidth);
    bool drawn = textDraw(font, canvas, shownTitle, 12, 10, 0x00FFFFFF);
    if (canvas.height >= 52)
        drawn = textDraw(font, canvas, shownContent, 12, 42, 0x00D5DDE5) && drawn;
    if (!drawn)
        return false;

    toast.leftMouseDown = false;
    windowSetOpacity(&toast.window, 0);
    toast.opacity = 0;
    windowCommit(&toast.window);
    toast.shownAt = uticks();
    toast.duration = toastDurationMs;
    toast.expiresAt = toast.shownAt + toast.duration;
    return true;
}

void toastHandleEvent(DesktopToast* toast, GfxEvent* event) @nogc nothrow
{
    if (toast.window.id == 0 || event.surface != toast.window.id)
        return;

    if (event.type == GFX_EV_MOUSE)
    {
        bool leftDown = (event.c & GFX_BTN_LEFT) != 0;
        if (leftDown)
            toast.leftMouseDown = true;
        else if (toast.leftMouseDown)
        {
            toast.leftMouseDown = false;
            if (event.a >= 0 && event.b >= 0 &&
                event.a < toast.window.canvas.width && event.b < toast.window.canvas.height)
            {
                toastClose(toast);
                return;
            }
        }
    }

    windowHandleEvent(&toast.window, event);
}

void toastUpdate(DesktopToast* toast, ulong now) @nogc nothrow
{
    if (toast.window.id == 0)
        return;
    if (now >= toast.expiresAt)
    {
        toastClose(toast);
        return;
    }

    ulong duration = toast.duration;
    ulong fadeIn = toastFadeInDurationMs;
    ulong fadeOut = toastFadeOutDurationMs;
    if (fadeIn + fadeOut > duration)
    {
        fadeIn = duration / 2;
        fadeOut = duration - fadeIn;
    }

    ubyte opacity;
    if (fadeIn != 0 && now < toast.shownAt + fadeIn)
    {
        ulong elapsed = now - toast.shownAt;
        opacity = cast(ubyte)(cast(ulong)toastOpacity * elapsed / fadeIn);
    }
    else if (fadeOut != 0 && now >= toast.expiresAt - fadeOut)
    {
        ulong remaining = toast.expiresAt - now;
        opacity = cast(ubyte)(cast(ulong)toastOpacity * remaining / fadeOut);
    }
    else
        opacity = toastOpacity;

    if (opacity != toast.opacity)
    {
        toast.opacity = opacity;
        windowSetOpacity(&toast.window, opacity);
    }
}

void toastClose(DesktopToast* toast) @nogc nothrow
{
    if (toast.window.id != 0)
        windowClose(&toast.window);
    toast.shownAt = 0;
    toast.duration = 0;
    toast.expiresAt = 0;
    toast.opacity = 0;
    toast.leftMouseDown = false;
}
