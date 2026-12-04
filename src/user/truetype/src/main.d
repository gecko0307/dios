/*
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the software
to the public domain. We make this dedication for the benefit of the
public at large and to the detriment of our heirs and successors.
We intend this to be an overt act of relinquishment in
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

import ulib.sys.dios;
import ulib.gfx;

int main(string[] args)
{
    if (args.length == 0)
    {
        uputs("Usage: truetype <font.ttf>\n");
        return 1;
    }

    TextFont font;
    if (!textFontLoad(&font, args[0].ptr))
    {
        uprintf("Error: cannot load a supported TrueType font from \"%s\"\n",
                args[0].ptr);
        return 1;
    }
    scope(exit) textFontDispose(&font);

    Window window;
    if (!windowCreate(&window, 640, 180))
    {
        uputs("Error: could not create a window\n");
        return 1;
    }
    scope(exit) windowClose(&window);

    windowSetTitle(&window, "Пример использования TrueType");
    if (!window.serverRunning)
        uputs("Warning: no graphics server running\n");
    else
    {
        GfxInfo gfxInfo;
        ugfxInfo(&gfxInfo);
        windowSetPosition(&window,
            cast(int)gfxInfo.width / 2 - window.canvas.width / 2,
            cast(int)gfxInfo.height / 2 - window.canvas.height / 2);
    }

    window.canvas.clear(rgb(20, 28, 44));

    auto text1Color = rgb(240, 245, 255);
    auto text2Color = rgb(150, 195, 220);

    textSetHeight(48, 48);
    if (!textDraw(&font, &window.canvas, "Привет, мир!",
                  28, 46, text1Color))
    {
        uputs("Error: could not draw sample text\n");
        return 1;
    }

    textSetHeight(24, 24);
    if (!textDraw(&font, &window.canvas,
                  "Растеризация TTF и рисование текста в UTF-8",
                  30, 118, text2Color))
    {
        uputs("Error: could not draw sample text\n");
        return 1;
    }

    bool running = true;
    bool redraw = true;
    while (running)
    {
        GfxEvent event;
        bool got = windowPoll(&window, &event, 16);
        while (got)
        {
            if (event.type == GFX_EV_CLOSE)
                running = false;
            else if (event.type == GFX_EV_SERVER && event.a != 0)
                redraw = true;

            got = windowPoll(&window, &event, 0);
        }

        if (redraw)
        {
            windowCommit(&window);
            redraw = false;
        }
    }

    return 0;
}
