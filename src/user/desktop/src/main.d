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

import ulib.logger;
import ulib.sys.dios;
import ulib.gfx;
import image;
import config;
import wallpaper;
import links;
import taskbar;
import menu;
import toast;
import ulib.sys.dios.notification;
import ulib.sys.dios.powerctl;

void openTerminal()
{
    // TODO: make configurable
    int terminalId = uspawn("/bin/gterm.elf", "", STDOUT_INHERIT);
    if (terminalId == -1)
        logError("Failed to run /bin/gterm.elf. GTerm is not installed");
}

void openBlackboard()
{
    // TODO: make configurable
    int blackboardId = uspawn("/bin/blackboard.elf", "", STDOUT_INHERIT);
    if (blackboardId == -1)
        logError("Failed to run /bin/blackboard.elf. Blackboard is not installed");
}

void launchMenuAction(MenuAction action)
{
    if (action == MenuAction.shutdown)
        upowerAction(ACTION_PC_SHUTDOWN, 0);
    else if (action == MenuAction.reboot)
        upowerAction(ACTION_PC_REBOOT, 0);
    else if (action == MenuAction.terminal)
        openTerminal();
    else if (action == MenuAction.blackboard)
        openBlackboard();
    else if (action == MenuAction.imageViewer)
    {
        int imageViewerId = uspawn("/bin/image.elf", "/home/lake.tga", STDOUT_INHERIT);
        if (imageViewerId == -1)
            logError("Failed to run /bin/image.elf. Image Viewer is not installed");
    }
    else if (action == MenuAction.clock)
    {
        int clockId = uspawn("/bin/clock.elf", "", STDOUT_INHERIT);
        if (clockId == -1)
            logError("Failed to run /bin/clock.elf. Clock is not installed");
    }
    else if (action == MenuAction.minigl)
    {
        int miniglId = uspawn("/bin/minigl.elf", "", STDOUT_INHERIT);
        if (miniglId == -1)
            logError("Failed to run /bin/minigl.elf. MiniGL Demo is not installed");
    }
}

/*
 * Redraw only the desktop links listed in `dirty` and commit only the rectangles that changed.
 */
void redrawDeskLinks(Window* desktop, TextFont* font, ref DeskLinksDirty dirty)
{
    deskLinksRedraw(&desktop.canvas, font, dirty);
    for (uint i = 0; i < dirty.count; i++)
    {
        Rect r = dirty.rects[i];
        windowCommitRect(desktop, r.x, r.y, r.width, r.height);
    }
}

__gshared GfxInfo gfxInfo;

__gshared int barY;

__gshared TextFont uiFont;

/*
 * Recompute everything that depends on the screen size, in one place.
 */
void applyScreen(
    Window* desktop,
    Window* taskbarWindow,
    Taskbar* taskbar,
    TextFont* font,
    AppMenu* menu,
    DesktopToast* toast)
{
    GfxInfo fresh;
    if (ugfxInfo(&fresh) != 0)
        return;
    if (fresh.width == gfxInfo.width && fresh.height == gfxInfo.height)
        return; // a duplicate of an event we already handled
    gfxInfo = fresh; // toastShow() and menuOpen() read this

    // Both were placed relative to the old taskbar / corner. Closing them is simpler than moving
    // them, and a toast lives four seconds anyway.
    menuClose(menu);
    toastClose(toast);

    // Wallpaper
    if (windowResize(desktop, gfxInfo.width, gfxInfo.height))
    {
        wallpaperDraw(&desktop.canvas);
        deskLinksDrawCells(&desktop.canvas, &uiFont);
        windowCommit(desktop);
    }
    else
        logError("Could not resize the desktop window");

    // Taskbar: same height, new width, glued to the new bottom edge
    uint barHeight = taskbarHeight < gfxInfo.height ? taskbarHeight : gfxInfo.height;
    barY = cast(int)(gfxInfo.height - barHeight);
    if (windowResize(taskbarWindow, gfxInfo.width, barHeight))
    {
        windowSetHints(taskbarWindow,
            GFX_WIN_BORDERLESS | GFX_WIN_FIXED | GFX_WIN_TOP | GFX_WIN_POSITION | GFX_WIN_NOFOCUS,
            0, barY);
        // Check whether the opacity belongs to the window or to the surface in ulib: if the new
        // surface comes up opaque, repeat windowSetOpacity() here.
        if (taskbarOpacity < 255)
            windowSetOpacity(taskbarWindow, taskbarOpacity);
        if (taskbarDraw(taskbar, &taskbarWindow.canvas, font))
            windowCommit(taskbarWindow);
    }
    else
        logError("Could not resize the taskbar window");
}

int main(string[] args)
{
    enableLogToStdout(false);
    setLogFilename("/log/desktop.log");
    scope(exit)
        logFinalize();
    
    if (utaskfind("desktop") != ugetpid())
    {
        logFatalError("Desktop manager is already running");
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

    string fontPath = "/etc/fonts/Inter/Inter-18pt-Medium.ttf";
    if (!textFontLoad(&uiFont, fontPath.ptr))
    {
        logFatalError("Could not load font {0}", fontPath);
        return 1;
    }
    scope(exit) textFontDispose(&uiFont);
    
    ImageBGRA wallpaperImg;
    bool wallpaperPresent = loadImage("/etc/desktop/wallpaper.tga", &wallpaperImg);
    scope(exit)
    {
        if (wallpaperImg.data.length)
            ufree(wallpaperImg.data.ptr);
    }
    if (wallpaperPresent)
        wallpaperInit(&wallpaperImg);
    
    deskLinksInit(&gfxInfo);
    scope(exit)
    {
        deskLinksRelease();
    }
    deskLinksScan("/home/desktop");
    
    Window desktop;
    if (!windowCreateDesktop(&desktop, gfxInfo.width, gfxInfo.height, 0, 0))
    {
        logFatalError("Could not create a desktop window");
        return 1;
    }

    if (!desktop.serverRunning)
        logWarning("No graphics server running");

    Canvas* canv = &desktop.canvas;
    
    // The background stays below application windows; a separate top-layer surface keeps the
    // taskbar visible and clickable even when an application covers the bottom of the screen.
    wallpaperDraw(canv);
    deskLinksDrawCells(canv, &uiFont);
    windowCommit(&desktop);

    uint barHeight = taskbarHeight < gfxInfo.height ? taskbarHeight : gfxInfo.height;
    barY = cast(int)(gfxInfo.height - barHeight);
    Window taskbarWindow;
    if (!windowCreate(&taskbarWindow, gfxInfo.width, barHeight))
    {
        logFatalError("Could not create the taskbar window");
        windowClose(&desktop);
        return 1;
    }
    windowSetHints(&taskbarWindow,
        GFX_WIN_BORDERLESS | GFX_WIN_FIXED | GFX_WIN_TOP | GFX_WIN_POSITION | GFX_WIN_NOFOCUS, 0, barY);
    if (taskbarOpacity < 255)
        windowSetOpacity(&taskbarWindow, taskbarOpacity);
    if (!taskbarDraw(&taskbar, &taskbarWindow.canvas, &uiFont))
    {
        logFatalError("Could not rasterize taskbar text");
        windowClose(&taskbarWindow);
        windowClose(&desktop);
        return 1;
    }
    windowCommit(&taskbarWindow);
    
    // TODO: configurable autorun
    string imageViewer = "/bin/image.elf";
    int imageViewerId = uspawn(imageViewer.ptr, "/etc/desktop/splash.tga", STDOUT_INHERIT);
    if (imageViewerId == -1)
        logFmt(LogLevel.Warning, "Failed to run {0}. Image Viewer is not installed", imageViewer);
    
    bool running = true;
    AppMenu menu;
    
    int mouseX = 0;
    int mouseY = 0;
    int oldMouseX = 0;
    int oldMouseY = 0;
    bool mouseDown = false;
    bool doubleClicked = false;
    bool clicked = false;
    ulong clickTime = uticks();
    bool hoverChanged = false;
    bool taskbarChanged = false;
    bool screenChanged = false;
    uint clickedSurface = 0;
    ulong nextClockCheck = uticks() + 1000;
    IpcEndpoint notificationEndpoint = 0;
    long notificationEndpointResult = ipcEndpointCreate(0);
    if (notificationEndpointResult > 0)
        notificationEndpoint = cast(IpcEndpoint)notificationEndpointResult;
    else
        logFmt(LogLevel.Warning, "Cannot create notification endpoint ({0})", cast(int)notificationEndpointResult);

    DesktopToast toast;
    ulong nextBrokerRegistration = 0;
    bool brokerUnavailableReported = false;

    while(running)
    {
        bool menuWasOpen = menuIsOpen(&menu);
        clicked = false;
        doubleClicked = false;
        hoverChanged = false;
        taskbarChanged = false;
        clickedSurface = 0;
        MenuAction selectedAction = MenuAction.none;
        
        GfxEvent event;
        int got = ugfxPoll(&event, 16);
        while(got == 1)
        {
            if (event.type == GFX_EV_WM_SCREEN)
                screenChanged = true; // whichever window it was sent to
            else if (event.surface == desktop.id)
                windowHandleEvent(&desktop, &event);
            else if (event.surface == taskbarWindow.id)
                windowHandleEvent(&taskbarWindow, &event);
            toastHandleEvent(&toast, &event);
            if (menuIsOpen(&menu) && event.surface == menu.window.id)
                windowHandleEvent(&menu.window, &event);

            if (event.surface == desktop.id && event.type == GFX_EV_CLOSE)
                running = false;
            else if (event.surface == desktop.id && event.type == GFX_EV_WM_TASK_RESET)
                taskbarChanged = taskbarResetTasks(&taskbar) || taskbarChanged;
            else if (event.surface == desktop.id && event.type == GFX_EV_WM_TASK_STATE)
                taskbarChanged = taskbarSetTask(&taskbar, cast(uint)event.a, cast(uint)event.b,
                                                event.c, event.d != 0) || taskbarChanged;
            else if (event.surface == desktop.id && event.type == GFX_EV_WM_TASK_TITLE)
                taskbarChanged = taskbarSetTaskTitle(&taskbar, &event) || taskbarChanged;
            else if (event.surface == taskbarWindow.id && event.type == GFX_EV_MOUSE_LEAVE)
                hoverChanged = taskbarUpdateHover(&taskbar, -1, -1) || hoverChanged;
            else if (event.surface == taskbarWindow.id && event.type == GFX_EV_MOUSE)
            {
                // event.a, event.b: position inside the window
                // event.c: buttons
                // event.d: wheel
                mouseX = event.a;
                mouseY = event.b;
                if (taskbarUpdateHover(&taskbar, mouseX, mouseY))
                    hoverChanged = true;
                if ((event.c & GFX_BTN_LEFT) != 0)
                {
                    mouseDown = true;
                    /*
                    if (!doubleClicked)
                    {
                        if (uticks() - clickTime <= 500 &&
                            oldMouseX == mouseX && oldMouseY == mouseY)
                        {
                            mouseDown = false;
                            doubleClicked = true;
                            clickedSurface = event.surface;
                        }
                    }
                    */
                }
                else if (mouseDown)
                {
                    mouseDown = false;
                    clicked = true;
                    clickedSurface = event.surface;
                    clickTime = uticks();
                    oldMouseX = mouseX;
                    oldMouseY = mouseY;
                }
            }
            else if (menuIsOpen(&menu) && event.surface == menu.window.id)
            {
                if (event.type == GFX_EV_FOCUS && event.a == 0)
                    menuClose(&menu);
                else if (event.type == GFX_EV_CLOSE)
                    menuClose(&menu);
                else if (event.type == GFX_EV_KEY && event.b == 27)
                    menuClose(&menu);
                else if (event.type == GFX_EV_MOUSE)
                {
                    if (!menuHandleMouse(&menu, event.a, event.b, event.c, &selectedAction))
                    {
                        logFatalError("Could not rasterize applications menu text");
                        running = false;
                    }
                    if (selectedAction != MenuAction.none)
                        menuClose(&menu);
                }
            }
            else if (event.surface == desktop.id && event.type == GFX_EV_MOUSE)
            {
                mouseX = event.a;
                mouseY = event.b;
                if ((event.c & GFX_BTN_LEFT) != 0)
                {
                    mouseDown = true;
                    if (!doubleClicked)
                    {
                        if (uticks() - clickTime <= 500 &&
                            oldMouseX == mouseX && oldMouseY == mouseY)
                        {
                            mouseDown = false;
                            doubleClicked = true;
                            clickedSurface = event.surface;
                        }
                    }
                }
                else if (mouseDown)
                {
                    mouseDown = false;
                    clicked = true;
                    clickedSurface = event.surface;
                    clickTime = uticks();
                    oldMouseX = mouseX;
                    oldMouseY = mouseY;
                }
            }
            
            got = ugfxPoll(&event, 0);
        }
        
        if (screenChanged)
            applyScreen(&desktop, &taskbarWindow, &taskbar, &uiFont, &menu, &toast);

        if (notificationEndpoint != 0)
        {
            ulong now = uticks();
            if (now >= nextBrokerRegistration)
            {
                NotifyRegistration registration;
                registration.type = NOTIFY_REGISTER_DESKTOP;
                registration.reserved = 0;
                int registrationResult = ipcSend(notificationEndpoint, IPC_BROKER_ENDPOINT,
                    &registration, NotifyRegistration.sizeof);
                if (registrationResult == 0)
                    brokerUnavailableReported = false;
                else if (!brokerUnavailableReported)
                {
                    logFmt(LogLevel.Warning, "Notification registration failed ({0}); will retry", registrationResult);
                    brokerUnavailableReported = true;
                }
                nextBrokerRegistration = now + 1000;
            }

            align(8) ubyte[IPC_MAX_MESSAGE_SIZE] notificationBuffer;
            for (;;)
            {
                IpcMessageInfo notificationInfo;
                int received = ipcTryReceive(notificationEndpoint,
                    notificationBuffer.ptr, notificationBuffer.length, &notificationInfo);
                if (received == 0)
                    break;
                if (received < 0)
                {
                    logFmt(LogLevel.Warning, "Notification receive failed ({0})", received);
                    ipcEndpointClose(notificationEndpoint);
                    notificationEndpoint = 0;
                    break;
                }

                NotifyHeader header;
                if (!notifyMessageParse(notificationBuffer.ptr, notificationInfo.length, &header))
                    continue;

                const(char)* text = cast(const(char)*)(notificationBuffer.ptr + NotifyHeader.sizeof);
                const(char)[] title = text[0 .. header.titleLength];
                const(char)[] content = text[header.titleLength .. header.titleLength + header.contentLength];
                logFmt(LogLevel.Info, "[{0}] {1}", title, content);
                if (!toastShow(&toast, &uiFont, &gfxInfo, title, content))
                    logWarning("Could not display notification");
            }
        }
        toastUpdate(&toast, uticks());
        if (uticks() >= nextClockCheck)
        {
            nextClockCheck = uticks() + 1000;
            taskbarChanged = taskbarUpdateClock(&taskbar) || taskbarChanged;
        }
        if (hoverChanged || taskbarChanged)
        {
            if (!taskbarDraw(&taskbar, &taskbarWindow.canvas, &uiFont))
            {
                logFatalError("Could not rasterize taskbar text");
                running = false;
            }
            else
                windowCommit(&taskbarWindow);
        }
        
        if (doubleClicked)
        {
            if (clickedSurface == desktop.id)
            {
                DeskLinksDirty dirty;
                if (deskLinksDoubleClick(mouseX, mouseY, dirty))
                    redrawDeskLinks(&desktop, &uiFont, dirty);
            }
        }
        else if (clicked)
        {
            TaskbarAction action = clickedSurface == taskbarWindow.id
                ? taskbarActionAt(&taskbar, mouseX, mouseY) : TaskbarAction.none;
            if (menuWasOpen && action != TaskbarAction.menu)
                menuClose(&menu);
            if (action == TaskbarAction.menu)
            {
                if (menuWasOpen)
                    menuClose(&menu);
                else if (!menuOpen(&menu, &uiFont, gfxInfo.width, gfxInfo.height, 0, barY))
                    logError("Could not open applications menu\n");
            }
            else if (action == TaskbarAction.terminal)
                openTerminal();
            else if (clickedSurface == taskbarWindow.id)
            {
                uint taskId = taskbarTaskAt(&taskbar, mouseX, mouseY);
                if (taskId != 0)
                {
                    GfxEvent request;
                    request.type = GFX_EV_WM_TASK_ACTION;
                    request.a = cast(int)taskId;
                    if (ugfxSend(taskbarWindow.id, &request) != 0)
                        logError("Could not send the taskbar window action to gfxd");
                }
            }
            else if (clickedSurface == desktop.id)
            {
                DeskLinksDirty dirty;
                if (deskLinksSingleClick(mouseX, mouseY, dirty))
                    redrawDeskLinks(&desktop, &uiFont, dirty);
            }
        }
        if (selectedAction != MenuAction.none)
            launchMenuAction(selectedAction);
    }

    menuClose(&menu);
    toastClose(&toast);
    if (notificationEndpoint != 0)
        ipcEndpointClose(notificationEndpoint);
    windowClose(&taskbarWindow);
    windowClose(&desktop);
    
    return 0;
}
