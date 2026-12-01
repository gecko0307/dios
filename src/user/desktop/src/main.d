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
module main;

/*
 * DIOS Desktop Manager.
 * Work-in-progress.
 */

import ulib.dios;
import ulib.gfx;
import image;
import config;
import wallpaper;
import taskbar;

void openTerminal()
{
    // TODO: make configurable
    int terminalId = uspawn("/bin/gterm.elf", "", STDOUT_INHERIT);
    if (terminalId == -1)
        uprintf("Warning: failed to run /bin/gterm.elf. GTerm is not installed\n");
}

void openBlackboard()
{
    // TODO: make configurable
    int blackboardId = uspawn("/bin/blackboard.elf", "", STDOUT_INHERIT);
    if (blackboardId == -1)
        uprintf("Warning: failed to run /bin/blackboard.elf. Blackboard is not installed\n");
}

__gshared GfxInfo gfxInfo;

int main(string[] args)
{
    if (utaskfind("desktop") != ugetpid())
    {
        uprintf("Desktop manager is already running");
        return 0;
    }
    
    ugfxInfo(&gfxInfo);
    
    ImageBGRA iconsImg;
    bool taskbarIconsPresent = loadImage("/etc/desktop/taskbar-icons.tga", &iconsImg);
    if (!taskbarIconsPresent)
    {
        return 1;
    }
    scope(exit)
    {
        if (iconsImg.data.length)
            ufree(iconsImg.data.ptr);
    }
    Taskbar taskbar;
    taskbarInit(&taskbar, &iconsImg);
    
    ImageBGRA wallpaperImg;
    bool wallpaperPresent = loadImage("/etc/desktop/wallpaper.tga", &wallpaperImg);
    scope(exit)
    {
        if (wallpaperImg.data.length)
            ufree(wallpaperImg.data.ptr);
    }
    if (wallpaperPresent)
        wallpaperInit(&wallpaperImg);
    
    Window desktop;
    if (!windowCreateDesktop(&desktop, gfxInfo.width, gfxInfo.height, 0, 0))
    {
        uprintf("Error: could not create a desktop window\n");
        return 1;
    }

    if (!desktop.serverRunning)
        uprintf("Warning: no graphics server running\n");

    Canvas* canv = &desktop.canvas;
    
    // Draw desktop background
    wallpaperDraw(canv);

    taskbarDraw(&taskbar, canv);
    
    // TODO: make configurable
    int imageViewerId = uspawn("/bin/image.elf", "/etc/desktop/splash.tga", STDOUT_INHERIT);
    if (imageViewerId == -1)
        uprintf("gfxd: failed to run /bin/image.elf. Image Viewer is not installed\n");
    
    bool running = true;
    
    int mouseX = 0;
    int mouseY = 0;
    bool mouseDown = false;
    bool clicked = false;
    bool hoverChanged = false;

    while(running)
    {
        clicked = false;
        hoverChanged = false;
        
        GfxEvent event;
        bool got = windowPoll(&desktop, &event, 16);
        while(got)
        {
            if (event.type == GFX_EV_CLOSE)
                running = false;
            else if (event.type == GFX_EV_MOUSE)
            {
                // event.a, event.b: position inside the window
                // event.c: buttons
                // event.d: wheel
                mouseX = event.a;
                mouseY = event.b;
                if (taskbarUpdateHover(&taskbar, mouseX, mouseY))
                    hoverChanged = true;
                if ((event.c & GFX_BTN_LEFT) != 0)
                    mouseDown = true;
                else if (mouseDown)
                {
                    mouseDown = false;
                    clicked = true;
                }
            }
            
            got = windowPoll(&desktop, &event, 0);
        }
        if (hoverChanged)
            taskbarDraw(&taskbar, canv);
        windowCommit(&desktop);
        
        // TODO: poll events for menu window
        
        if (clicked)
        {
            TaskbarAction action = taskbarActionAt(&taskbar, mouseX, mouseY);
            if (action == TaskbarAction.menu)
            {} // TODO: show menu
            else if (action == TaskbarAction.terminal)
                openTerminal();
            else if (action == TaskbarAction.blackboard)
                openBlackboard();
        }
    }

    windowClose(&desktop);
    
    return 0;
}
