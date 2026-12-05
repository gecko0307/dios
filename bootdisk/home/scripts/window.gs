let win = window.open(320, 200, "GScript app");
if (win == null)
{
    print "Could not open a window";
}
else
{
    win.clear(window.rgb(24, 32, 48));
    win.fillRect(20, 20, 80, 50, window.rgb(240, 160, 64));
    win.commit();

    let running = true;
    while (running)
    {
        let event = win.poll(100);
        if (event != null && event.kind == window.CLOSE)
            running = false;
    }
    win.close();
}
