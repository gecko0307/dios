# Game Development for DIOS

Games are essentially graphical applications that respond to user actions in real time. When a user presses a key or moves the mouse, the program's logic reacts instantly, and the graphical output is synchronized with this logic for every frame. DIOS supports such a scenario, however, the graphics stack is limited to 2D-only rendering without hardware acceleration. Consequently, achieving the performance required for smooth gameplay is only feasible at low resolutions. The use of 3D graphics is possible solely through software rasterization, which imposes an additional computational burden due to the need to perform a large volume of vector calculations.

You can use the following template for interactive real-time applications:

```d
import ulib.sys.dios;
import ulib.core.io;
import ulib.gfx;

int main(string[] args)
{
    Window window;
    bool running = true;
    
    if (!windowCreate(&window, 320, 240))
    {
        printLn("Error: could not create a window");
        return 1;
    }
    windowSetTitle(&window, "Relative mouse test");
    
    if (!window.serverRunning)
        printLn("Warning: no graphics server running\n");
    else
    {
        GfxInfo gfxInfo;
        ugfxInfo(&gfxInfo);

        int windowX = gfxInfo.width / 2 - 320 / 2;
        int windowY = gfxInfo.height / 2 - 240 / 2;
        windowSetPosition(&window, windowX, windowY);
    }
    
    windowSetKeyEvents(&window, true);
    windowSetRelMouseMode(&window, true);
    
    windowCommit(&window);
    
    while(running)
    {
        GfxEvent event;
        bool got = windowPoll(&window, &event, 16);
        while(got)
        {
            if (event.type == GFX_EV_CLOSE)
                running = false;
            else if (event.type == GFX_EV_MOUSE_REL)
                printFmtLn("{0} {1}", event.a, event.b);
            
            got = windowPoll(&window, &event, 0);
        }
        
        if (window.keyDown[SC_ESCAPE])
            running = false;
        else if (window.keyDown[SC_UP])
            printLn("UP");
        else if (window.keyDown[SC_DOWN])
            printLn("DOWN");
        else if (window.keyDown[SC_LEFT])
            printLn("LEFT");
        else if (window.keyDown[SC_RIGHT])
            printLn("RIGHT");
        
        //Canvas* c = &window.canvas;
        //c.blit(&imgCanvas, 0, 0);
        
        //windowCommit(&window);
    }
    
    return 0;
}
```
