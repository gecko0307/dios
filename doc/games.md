# Game Development for DIOS

Games are essentially graphical applications that respond to user actions in real time. When a user presses a key or moves the mouse, the program's logic reacts instantly, and the graphical output is synchronized with this logic for every frame. DIOS supports such a scenario, however, the graphics stack is limited to 2D-only rendering without hardware acceleration. Consequently, achieving the performance required for adequate gaming is only feasible at low resolutions. The use of 3D graphics is possible solely through software rasterization, which imposes an additional computational burden due to the need to perform a large volume of vector calculations.

Consistent framerates in games require careful main loop and time management. ulib provides all necessary functions for that. You can use the following template for frame-paced interactive real-time applications:

```d
import ulib.sys.dios;
import ulib.core.io;
import ulib.gfx;
import ulib.time.timer;

enum WIN_WIDTH = 640;
enum WIN_HEIGHT = 480;

int main(string[] args)
{
    Window window;
    bool running = true;

    if (!windowCreate(&window, WIN_WIDTH, WIN_HEIGHT))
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
        // Put the window to the center of the screen
        int windowX = gfxInfo.width / 2 - WIN_WIDTH / 2;
        int windowY = gfxInfo.height / 2 - WIN_HEIGHT / 2;
        windowSetPosition(&window, windowX, windowY);
    }

    windowSetKeyEvents(&window, true);
    windowSetRelMouseMode(&window, true);
    Canvas* canvas = &window.canvas;
    canvas.clear(0x00202020);

    windowCommit(&window);

    // Initial rectangle position is the center of the window
    float px = WIN_WIDTH / 2 - 10;
    float py = WIN_HEIGHT / 2 - 10;

    // Frame pacing.
    // The kernel wakes sleeping programs on its timer tick only (250 Hz), so a wait
    // is never shorter than asked and can be up to one tick longer. Therefore:
    //   - deadlines are ABSOLUTE times (nextFrame), so a wait that came out long does not push the next frames back;
    //   - waking up because of an event does not start a new wait and does not lose the time that has passed;
    //   - movement uses the real time since the last frame, so it stays smooth when frames are a bit uneven.
    enum double frameTime = 1.0 / 60.0;
    double lastFrame = getTime();
    double nextFrame = lastFrame + frameTime;

    // Mouse motion that arrived since the last frame
    float mouseDx = 0.0f;
    float mouseDy = 0.0f;

    while (running)
    {
        // Sleep until the next frame is due, but wake up for events
        double now = getTime();
        long waitMs = cast(long)((nextFrame - now) * 1000.0);
        if (waitMs < 0)
            waitMs = 0;

        GfxEvent event;
        bool got = windowPoll(&window, &event, waitMs);
        while (got)
        {
            if (event.type == GFX_EV_CLOSE)
                running = false;
            else if (event.type == GFX_EV_MOUSE_REL)
            {
                // Deltas are summed by the kernel when events are merged, and we sum them again here
                mouseDx += event.a;
                mouseDy += event.b;
            }

            got = windowPoll(&window, &event, 0);
        }

        if (!running)
            break;

        if (window.keyDown[SC_ESCAPE])
            break;

        now = getTime();
        if (now < nextFrame)
            continue; // woke up for an event: nothing is lost, nextFrame is an absolute time

        double delta = now - lastFrame;
        lastFrame = now;
        nextFrame += frameTime;
        if (nextFrame < now) // we fell behind (a slow frame): do not try to catch up with a burst of frames
            nextFrame = now + frameTime;

        // Update game logics
        float speed = 200.0f;
        float dx = 0.0f;
        float dy = 0.0f;
        if (window.keyDown[SC_UP])    dy -= 1.0f;
        if (window.keyDown[SC_DOWN])  dy += 1.0f;
        if (window.keyDown[SC_LEFT])  dx -= 1.0f;
        if (window.keyDown[SC_RIGHT]) dx += 1.0f;
        if (dx != 0.0f && dy != 0.0f) // diagonal: same speed as straight
        {
            dx *= 0.70710678f;
            dy *= 0.70710678f;
        }
        
        // Move the rectangle
        px += dx * speed * cast(float)delta;
        py += dy * speed * cast(float)delta;

        // The mouse moves it too!
        px += mouseDx;
        py += mouseDy;
        mouseDx = 0.0f;
        mouseDy = 0.0f;

        // Limit inside the window
        if (px < 0.0f) px = 0.0f;
        if (py < 0.0f) py = 0.0f;
        if (px > WIN_WIDTH - 20.0f) px = WIN_WIDTH - 20.0f;
        if (py > WIN_HEIGHT - 20.0f) py = WIN_HEIGHT - 20.0f;

        // Render to the window's canvas
        canvas = &window.canvas;
        canvas.clear(0x00202020);
        canvas.fillRect(cast(int)px, cast(int)py, 20, 20, 0x00FF0000);

        // Present on screen
        windowCommit(&window);
    }

    return 0;
}
```

This code renders a red rectangle and allows to move it with arrow keys and the mouse. While the app is running, the mouse is in relative mode: the cursor is not visible, and the mouse coordinates are relative deltas.
