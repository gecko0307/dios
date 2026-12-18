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

/*
 * The Saturn menu.
 *
 *   +---------------------------------------+
 *   |  [ Search applications              ] |  type anywhere: filters the tiles; Enter launches the first hit
 *   |   [icon] [icon] [icon] [icon]         |  tiles with the icons of the applications, arrows / mouse
 *   |   [icon] [icon]                       |
 *   +---------------------------------------+
 *   |  6 apps              Restart Shut down|
 *   +---------------------------------------+
 */
module menu;

import ulib.sys.dios;
import ulib.core.memory;
import ulib.core.ownership;
import ulib.container.array;
import ulib.gfx;
import ulib.ui;
import config;
import links;

enum MenuAction
{
    none,
    shutdown,
    reboot,
    terminal,
    fsbrowser,
    blackboard,
    imageViewer,
    clock,
    minigl
}

/// An application in the menu. `keywords` are extra words the search matches.
struct AppEntry
{
    string label;
    string elf;
    string args;
    MenuAction action;
    string keywords;
}

private enum int appCount = 6;

// TODO: make configurable
private immutable AppEntry[appCount] apps =
[
    AppEntry("Terminal", "/bin/gterm.elf", "", MenuAction.terminal, "console shell command line cmd"),
    AppEntry("FS Browser", "/bin/fsbrowser.elf", "", MenuAction.fsbrowser, "files folders directory explorer manager"),
    AppEntry("Blackboard", "/bin/blackboard.elf", "", MenuAction.blackboard, "draw paint sketch board"),
    AppEntry("Image Viewer", "/bin/image.elf", "/home/lake.tga", MenuAction.imageViewer, "pictures photos images tga"),
    AppEntry("Clock", "/bin/clock.elf", "", MenuAction.clock, "time watch"),
    AppEntry("MiniGL", "/bin/minigl.elf", "", MenuAction.minigl, "3d demo opengl graphics")
];

/// The catalog entry that belongs to `action`, or null (shutdown, reboot, none)
const(AppEntry)* menuAppFor(MenuAction action)
{
    for (size_t i = 0; i < appCount; i++)
    {
        if (apps[i].action == action)
            return &apps[i];
    }
    return null;
}

// Layout, in pixels. The window height is computed from these, so they must match the widgets below ----

private enum int mBorder = 1;
private enum int mHeader = 72;
private enum int mPadX = 12;
private enum int mPadTop = 12;
private enum int mPadBottom = 12;
private enum int mSpacing = 10;
private enum int mSearch = 32;
private enum int mFooter = 44; // 30 px buttons + 7 + 7
private enum int mPowerH = 30;
private enum int mTileW = 100;
private enum int mTileH = 104;

// Shared state

private __gshared int[appCount] appIconIds = -1;    // IDs in deskLinksGrid.icons, -1: the application has no icon
private __gshared ImageBGRA* brandSheet;            // the taskbar icon sheet: Saturn is its first 48 x 48 icon
private __gshared Font bodyFont;
private __gshared Font titleFont;

/**
 * Call once at startup, after deskLinksInit(): loads the icons of the applications (from the .icon section of
 * their ELF files, like the desktop links) and remembers the sheet that holds the Saturn icon.
 */
void menuInit(ImageBGRA* taskbarIcons)
{
    brandSheet = taskbarIcons;
    for (size_t i = 0; i < appCount; i++)
    {
        int id = -1;
        if (deskLinkGetIconFromElf(apps[i].elf, &id))
            appIconIds[i] = id;
    }
}

// Search

private char lowerAscii(char c)
{
    return (c >= 'A' && c <= 'Z') ? cast(char)(c + 32) : c;
}

private bool containsNoCase(const(char)[] hay, const(char)[] needle)
{
    if (needle.length == 0)
        return true;
    if (needle.length > hay.length)
        return false;
    for (size_t i = 0; i + needle.length <= hay.length; i++)
    {
        size_t j = 0;
        while (j < needle.length && lowerAscii(hay[i + j]) == lowerAscii(needle[j]))
            j++;
        if (j == needle.length)
            return true;
    }
    return false;
}

/// The applications that match the search text, as rows for the TileGrid
class AppModel: ListModel
{
    Array!int rows; // indices into `apps`

    ~this()
    {
        rows.free();
    }

    void filter(const(char)[] query)
    {
        rows.free();
        for (int i = 0; i < appCount; i++)
        {
            if (containsNoCase(apps[i].label, query) || containsNoCase(apps[i].keywords, query))
                rows.insertBack(i);
        }
    }

    size_t count()
    {
        return rows.length;
    }

    const(char)[] text(size_t row)
    {
        return apps[rows[row]].label;
    }

    const(ImageBGRA)* icon(size_t row)
    {
        int id = appIconIds[rows[row]];
        if (id < 0 || cast(size_t)id >= deskLinksGrid.icons.length)
            return null;
        return &deskLinksGrid.icons.data[id].image;
    }

    MenuAction actionAt(size_t row)
    {
        return apps[rows[row]].action;
    }
}

// Custom widgets: this is what extending ulib.ui looks like

/// The top band: gradient, a few stars, the Saturn icon and the title
class MenuHeader: Widget
{
    this(Widget parent)
    {
        super(parent);
    }

    override Size measure(Size avail)
    {
        return Size(0, mHeader);
    }

    override void paint(Canvas c)
    {
        fillGradientH(&c, 0, 0, c.width, c.height, menuHeader, menuHeaderEnd);

        // a fixed pseudo-random sky: the same stars every time
        uint seed = 0x2F6B1D;
        for (int i = 0; i < 46; i++)
        {
            seed = seed * 1664525 + 1013904223;
            int x = cast(int)((seed >> 8) % cast(uint)c.width);
            seed = seed * 1664525 + 1013904223;
            int y = cast(int)((seed >> 8) % cast(uint)c.height);
            seed = seed * 1664525 + 1013904223;
            uint a = 50 + (seed >> 24) % 150;
            plotBlend(&c, x, y, 0x00FFFFFF, a);
            if (i % 9 == 0)     // a few of them twinkle
            {
                plotBlend(&c, x - 1, y, 0x00FFFFFF, a / 2);
                plotBlend(&c, x + 1, y, 0x00FFFFFF, a / 2);
                plotBlend(&c, x, y - 1, 0x00FFFFFF, a / 2);
                plotBlend(&c, x, y + 1, 0x00FFFFFF, a / 2);
            }
        }

        if (brandSheet !is null)
            drawImageAlpha(&c, brandSheet, 0, 0, 48, 48, 16, (c.height - 48) / 2);

        int titleH = fontHeight(&titleFont);
        int subH = fontHeight(&bodyFont);
        int top = (c.height - (titleH + 4 + subH)) / 2;
        fontDraw(&titleFont, &c, "DIOS", 76, top, menuText);
        fontDraw(&bodyFont, &c, "Applications", 77, top + titleH + 4, 0x00B8C4E0);

        c.hline(0, c.height - 1, c.width, menuBorder);
    }
}

enum PowerKind
{
    restart,
    shutdown
}

/// A flat button with a drawn glyph. The first click arms it, the second one acts.
class PowerButton: Button
{
    PowerKind kind;
    bool confirming;
    string confirmation = "Are you sure?";

    this(Widget parent, PowerKind kind)
    {
        super(parent, "");
        this.kind = kind;
    }

    private const(char)[] normalLabel()
    {
        return kind == PowerKind.restart ? "Restart" : "Shut down";
    }

    void setConfirming(bool on)
    {
        if (confirming == on)
            return;
        confirming = on;
        invalidate();
    }

    override Size measure(Size avail)
    {
        // wide enough for both texts, so the button does not change size when it is armed
        int textW = imax(fontWidth(uiTheme.font, confirmation), fontWidth(uiTheme.font, normalLabel()));
        return Size(12 + 16 + 8 + textW + 14, mPowerH);
    }

    override void paint(Canvas c)
    {
        bool lit = hot || focused;
        bool danger = kind == PowerKind.shutdown;

        if (confirming)
            c.fillRect(0, 0, c.width, c.height, pressed && hot ? menuDangerHover : menuDanger);
        else if (lit)
            c.fillRect(0, 0, c.width, c.height, danger ? menuDangerHover : menuHover);
        uint edge = menuBorder;
        if (confirming || (lit && danger))
            edge = menuDanger;
        else if (lit)
            edge = menuAccent;
        c.rect(0, 0, c.width, c.height, edge);

        uint ink = (lit || confirming) ? menuText : menuDim;
        float cx = 20.0f;
        float cy = c.height * 0.5f;
        if (danger)
        {
            // the power symbol: a ring open at the top and a stroke through the gap
            drawRingAA(&c, cx, cy, 6.0f, 1.8f, ink, 0.0f, -1.0f, 0.82f);
            drawSegmentAA(&c, cx, cy - 7.5f, cx, cy - 0.5f, 1.8f, ink);
        }
        else
        {
            // restart: a ring open at the upper right, with an arrow head at the end of the arc
            drawRingAA(&c, cx, cy, 6.0f, 1.8f, ink, 0.7071f, -0.7071f, 0.866f);
            drawSegmentAA(&c, cx + 2.33f, cy - 8.70f, cx + 5.03f, cy - 4.87f, 1.6f, ink);
            drawSegmentAA(&c, cx + 0.77f, cy - 2.90f, cx + 5.03f, cy - 4.87f, 1.6f, ink);
        }

        const(char)[] text = confirming ? confirmation : normalLabel();
        fontDraw(uiTheme.font, &c, text, 12 + 16 + 8, (c.height - fontHeight(uiTheme.font)) / 2, ink);
    }
}

// The menu

private size_t appendText(char[] buf, size_t n, const(char)[] s)
{
    for (size_t i = 0; i < s.length && n < buf.length; i++)
        buf[n++] = s[i];
    return n;
}

private size_t appendNumber(char[] buf, size_t n, ulong v)
{
    char[20] tmp;
    size_t len = 0;
    do
    {
        tmp[len++] = cast(char)('0' + v % 10);
        v /= 10;
    }
    while (v != 0);
    while (len > 0 && n < buf.length)
        buf[n++] = tmp[--len];
    return n;
}

// The look of the toolkit while the menu is open: the desktop's colors from config.d
private void applyMenuTheme()
{
    themeSetDark(&bodyFont);
    uiTheme.window = menuBackground;
    uiTheme.panel = menuPanel;
    uiTheme.field = menuField;
    uiTheme.text = menuText;
    uiTheme.textDim = menuDim;
    uiTheme.border = menuBorder;
    uiTheme.buttonHot = menuTileHover;
    uiTheme.accent = menuAccent;
    uiTheme.selection = menuHover;
    uiTheme.selectionText = menuText;
    uiTheme.controlHeight = mSearch;
    uiTheme.spacing = mSpacing;
}

class StartMenu
{
    UIWindow window;
    AppModel model;
    TextField search;
    TileGrid grid;
    Label status;
    PowerButton restartButton;
    PowerButton shutdownButton;

    MenuAction pending; // what the user chose; menuHandleEvent hands it to the desktop
    ulong openedAt;
    ulong confirmUntil;
    int lastOpacity = -1;
    bool fadeDone;
    
    int x = 0;
    int y = 0;
    //int yOffsetStart = 32;
    //int yOffset = 32;

    ~this()
    {
        if (window !is null)
            Delete(window);
        if (model !is null)
            Delete(model);
    }

    bool open(uint screenWidth, uint screenHeight, int anchorX, int anchorY)
    {
        model = New!AppModel();
        model.filter(null);

        uint width = menuWidth < screenWidth ? menuWidth : screenWidth;
        int cols = imax(1, (cast(int)width - 2 * mBorder - 2 * mPadX) / mTileW);
        int rows = (appCount + cols - 1) / cols;

        // The grid scrolls if the applications do not fit above the taskbar
        int fixed = 2 * mBorder + mHeader + mPadTop + mSearch + mSpacing + mPadBottom + mFooter;
        int room = anchorY > 0 ? anchorY : cast(int)screenHeight;
        while (rows > 1 && fixed + rows * mTileH > room)
            rows--;
        int height = fixed + rows * mTileH;

        x = anchorX;
        y = anchorY - height;
        if (x + cast(int)width > cast(int)screenWidth)
            x = cast(int)screenWidth - cast(int)width;
        if (x < 0)
            x = 0;
        if (y < 0)
            y = 0;

        window = New!UIWindow(cast(Owner)null);
        if (!window.createPopup(width, cast(uint)height, x, y))
        {
            Delete(window);
            window = null;
            return false;
        }
        window.onKey = &this.keyHook;

        window.root.padding = Insets.all(mBorder);
        window.root.spacing = 0;
        window.root.border = true;

        //New!MenuHeader(window.root);

        auto content = New!VBox(window.root);
        content.flex = 1;
        content.padding = Insets(mPadX, mPadTop, mPadX, mPadBottom);
        content.spacing = mSpacing;

        search = New!TextField(content);
        search.setPlaceholder("Search applications");
        search.onChange = &this.searchChanged;
        search.onSubmit = &this.launchSelected;

        grid = New!TileGrid(content, model);
        grid.tileW = mTileW;
        grid.tileH = mTileH;
        grid.minSize = Size(0, rows * mTileH);
        grid.emptyText = "No matching applications";
        grid.onActivate = &this.launchSelected;
        grid.border = false;
        grid.reset();

        auto footer = New!HBox(window.root);
        footer.background = Background.Panel;
        footer.padding = Insets(mPadX, 7, mPadX, 7);
        footer.crossAlign = Align.Center;
        status = New!Label(footer, "");
        status.setColor(menuDim);
        New!Spacer(footer);
        restartButton = New!PowerButton(footer, PowerKind.restart);
        restartButton.onClick = &this.restartClicked;
        shutdownButton = New!PowerButton(footer, PowerKind.shutdown);
        shutdownButton.onClick = &this.shutdownClicked;
        updateStatus();

        grid.setFocus();

        // Opens transparent and fades in (update())
        windowSetOpacity(&window.win, 0);
        openedAt = uticks();
        window.update(); // lays out, paints and commits: the window appears
        return true;
    }

    private void updateStatus()
    {
        char[40] buf;
        size_t n = 0;
        size_t shown = model.count();
        if (shown == 0)
            n = appendText(buf[], n, "No matches");
        else
        {
            if (shown != appCount)
            {
                n = appendNumber(buf[], n, shown);
                n = appendText(buf[], n, " of ");
            }
            n = appendNumber(buf[], n, appCount);
            n = appendText(buf[], n, appCount == 1 ? " app" : " apps");
        }
        status.setText(buf[0 .. n]);
    }

    void searchChanged(Widget sender)
    {
        model.filter(search.text);
        grid.reset(); // selects the first hit, so Enter launches it
        updateStatus();
    }

    void launchSelected(Widget sender)
    {
        int row = grid.selected;
        if (row >= 0)
            pending = model.actionAt(cast(size_t)row);
    }

    // Restart and Shut down: the first click arms the button, a second one within menuConfirmMs acts
    private void powerClicked(PowerButton button, PowerButton other, MenuAction action)
    {
        if (button.confirming)
        {
            pending = action;
            return;
        }
        other.setConfirming(false);
        button.setConfirming(true);
        confirmUntil = uticks() + menuConfirmMs;
    }

    void restartClicked(Widget sender)
    {
        powerClicked(restartButton, shutdownButton, MenuAction.reboot);
    }

    void shutdownClicked(Widget sender)
    {
        powerClicked(shutdownButton, restartButton, MenuAction.shutdown);
    }

    /*
     * Keys that nobody in the focus chain used. Focus starts on the tiles (arrows and Enter work at once);
     * the first printable key moves it to the search field and is typed there, whatever has the focus.
     */
    bool keyHook(ref UIEvent e)
    {
        switch (e.key)
        {
            case SC_ESCAPE:
                if (search.text.length > 0)
                {
                    search.setText("");
                    searchChanged(search);
                    grid.setFocus();
                }
                else
                    window.close();
                return true;

            // the search field leaves Up / Down alone, so they drive the tiles from there
            case SC_UP:
                grid.moveSelection(0, -1);
                return true;
            case SC_DOWN:
                grid.moveSelection(0, 1);
                return true;

            case SC_BACKSPACE:
                if (search.text.length > 0 && !search.focused)
                {
                    search.setFocus();
                    search.event(e);
                    return true;
                }
                return false;

            default:
                if (e.ch >= 32 && e.ch != 127 && (e.mods & UI_MOD_CTRL) == 0 && !search.focused)
                    search.setFocus(); // not used up: UIWindow now delivers the character to the search field
                return false;
        }
    }

    void update(ulong now)
    {
        if (window is null || window.dead)
            return;

        if (!fadeDone)
        {
            ulong elapsed = now - openedAt;
            int opacity = menuOpacity;
            if (elapsed < menuFadeInMs)
                opacity = cast(int)(cast(ulong)menuOpacity * elapsed / menuFadeInMs);
            else
                fadeDone = true;
            //yOffset = yOffsetStart - yOffsetStart * cast(int)(elapsed / menuFadeInMs);
            if (opacity != lastOpacity)
            {
                lastOpacity = opacity;
                //windowSetPosition(&window.win, x, y + yOffset);
                windowSetOpacity(&window.win, cast(ubyte)opacity);
            }
        }

        if (confirmUntil != 0 && now >= confirmUntil)
        {
            restartButton.setConfirming(false);
            shutdownButton.setConfirming(false);
            confirmUntil = 0;
        }

        window.update();
    }
}

struct AppMenu
{
    StartMenu ui;
}

bool menuIsOpen(AppMenu* menu)
{
    return menu.ui !is null;
}

/// Is `surface` the menu's window? (Events with this surface id go to menuHandleEvent.)
bool menuOwnsSurface(AppMenu* menu, uint surface)
{
    return menu.ui !is null && menu.ui.window !is null && menu.ui.window.ownsSurface(surface);
}

/// Opens the menu above (anchorX, anchorY), the top left corner of the taskbar. False if it could not be created.
bool menuOpen(AppMenu* menu, TextFont* font, uint screenWidth, uint screenHeight, int anchorX, int anchorY)
{
    if (font is null || screenWidth == 0 || screenHeight == 0)
        return false;
    if (menu.ui !is null)
        menuClose(menu);

    // The toolkit's fonts share the desktop's face, at the sizes the menu needs
    fontAttach(&bodyFont, font, 16);
    fontAttach(&titleFont, font, 24);
    applyMenuTheme();

    StartMenu m = New!StartMenu();
    if (!m.open(screenWidth, screenHeight, anchorX, anchorY))
    {
        Delete(m);
        return false;
    }
    menu.ui = m;
    return true;
}

void menuClose(AppMenu* menu)
{
    if (menu.ui !is null)
    {
        Delete(menu.ui);
        menu.ui = null;
    }
}

/**
 * One event for the menu's surface. If the user activated something, `*action` is set (an application, or
 * reboot / shutdown) and the menu closes itself; the caller launches the action.
 */
bool menuHandleEvent(AppMenu* menu, GfxEvent* event, MenuAction* action)
{
    if (action !is null)
        *action = MenuAction.none;

    StartMenu m = menu.ui;
    if (m is null || m.window is null || m.window.dead)
        return true;

    m.window.handle(event);
    if (m.pending != MenuAction.none)
    {
        if (action !is null)
            *action = m.pending;
        m.pending = MenuAction.none;
        m.window.close();
    }
    return true;
}

/// Call once per iteration of the desktop loop. Closes the menu if its window was closed.
void menuUpdate(AppMenu* menu, ulong now)
{
    if (menu.ui is null)
        return;
    if (menu.ui.window is null || menu.ui.window.dead)
    {
        menuClose(menu);
        return;
    }
    menu.ui.update(now);
}
