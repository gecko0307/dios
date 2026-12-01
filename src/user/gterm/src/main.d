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

/**
 * GTerm - a terminal window.
 *
 * How it works: GTerm asks the kernel for an output channel (chCreate) and starts programs
 * with uspawn(), telling the kernel to send their uwrite()/uprintf() output to that channel
 * instead of the kernel console. It reads the channel (chRead) and draws the characters
 * into a grid of characters: 80x25 to begin with, and as big as the window when the user resizes it.
 *
 * Bytes GTerm understands: printable ASCII, '\n', '\r', 8 (backspace), 9 (tab), 12 (clear).
 *
 * Usage: type a program name with arguments and press Enter.
 * Programs are looked up as /bin/<name>.elf, /bin/<name>; a name with a '/' is used as given
 * (".elf" is tried too). Built-in commands: help, cd, clear, exit.
 *
 * A command ending with '&' runs in the background: the prompt comes back at once, and the
 * program's output appears above the line being typed. "[ID] done" is shown when it ends.
 * Without '&' the prompt waits for the program.
 *
 * Resizing: the grid gets as many columns and rows as fit in the window. The text stays where it is
 * (cut off at the right and bottom of a smaller window; if the cursor would be below it, the top lines
 * go instead), except for the command being typed, which is put back below the output at the new width.
 * Lines that were wrapped are not joined again, and what a narrower window hides is back when it is wider.
 *
 * Scrollback: the lines that scroll off the top (or are dropped by making the window smaller) are kept,
 * the last SB_LINES of them. The mouse wheel, or Shift+PageUp / Shift+PageDown / Shift+Home / Shift+End,
 * shows them; typing, or the next command, brings the view back to the bottom. Output that arrives
 * meanwhile does not move the view. Making the window taller takes lines back from the scrollback.
 * "clear" empties it. Lines are kept at their width when they scrolled off, cut at SB_W columns,
 * which is also the widest the window can be made. Rows of the screen are kept that wide too, so
 * a narrower window only hides the right of the lines.
 *
 * Not yet implemented:
 *  - input for the programs (they cannot read keys),
 *  - a way to stop a running program.
 */

import ulib.dios;
import ulib.gfx;

enum uint INIT_COLS = 80; // the size of the grid when the window opens
enum uint INIT_ROWS = 25;
enum int CELL_W = 7; // distance between two characters
enum int CELL_H = 14;
enum int GLYPH_W = 8; // size of a glyph in the font picture (wider than CELL_W: they overlap)
enum int GLYPH_H = 14;
enum int ATLAS_COLS = 16; // glyph c is at column c % 16, row c / 16
enum int MARGIN = 6; // empty border around the text, in pixels
enum int PAD_W = (GLYPH_W - CELL_W) + 2 * MARGIN; // window width that is not for the grid
enum int PAD_H = 2 * MARGIN;
enum uint WIN_W = INIT_COLS * CELL_W + PAD_W;
enum uint WIN_H = INIT_ROWS * CELL_H + PAD_H;
enum uint MIN_COLS = 20; // the user cannot make the window smaller than this
enum uint MIN_ROWS = 4;
enum uint SB_LINES = 1000; // lines of scrollback
enum uint SB_W = 512;      // columns kept per line; the window cannot be wider than this
enum int WHEEL_LINES = 3;  // lines per notch of the mouse wheel
enum uint COLOR_SCROLLBAR = 0x00806090;

enum uint COLOR_BG     = 0x003a004d; //0x00101820;
enum uint COLOR_FG     = 0x00FFFFFF; //0x00C8D0D8;
enum uint COLOR_CURSOR = 0x00FFFFFF; //0x00C8D0D8;

enum uint LINE_MAX = 200; // longest command line (the kernel allows 255 bytes of arguments)
enum uint NAME_MAX = 64;
enum uint PATH_MAX = 128;

enum uint MAX_BG = 8; // background programs that are watched (more can run, but without the "done" message)

enum uint MAX_READS_PER_FRAME = 16; // 16 x 256 bytes: a chatty program must not freeze the window
enum ulong BLINK_MS = 500;

__gshared Window win;
__gshared ImageBGRA fontImage;
__gshared Canvas font;
__gshared int tty = -1;

__gshared char* cells; // rows x SB_W characters, row after row; only the first `cols` of a row are shown
__gshared uint cols;
__gshared uint rows;
__gshared uint curX;
__gshared uint curY;

__gshared char* sb;     // SB_LINES x SB_W characters, a ring (null: no memory, no scrollback)
__gshared uint sbHead;  // where the next line goes
__gshared uint sbCount; // how many lines are kept
__gshared uint viewOff; // how many lines the view is scrolled back: 0 is the live screen

__gshared char[LINE_MAX] line;
__gshared uint lineLen;

__gshared bool running = true;
__gshared bool busy; // a program is running: no command line until it has ended
__gshared uint fgTask; // task id of the program the prompt waits for (when busy)
__gshared uint[MAX_BG] bgTasks; // task ids of the background programs, 0 = free slot
__gshared uint promptY; // row where the command line starts
__gshared bool parked; // the command line is taken off the screen while output is printed
__gshared bool dirty = true;
__gshared ulong blinkPhase;

// Screen grid

/// The scrollback line `age` lines ago (0 = the newest). age < sbCount.
const(char)* sbLine(uint age) @nogc nothrow
{
    return sb + cast(size_t)((sbHead + SB_LINES - 1 - age) % SB_LINES) * SB_W;
}

/// Keeps a row of n characters as the newest line.
void sbPush(const(char)* row, uint n) @nogc nothrow
{
    if (sb is null)
        return;
    char* dst = sb + cast(size_t)sbHead * SB_W;
    uint k = n < SB_W ? n : SB_W;
    for (uint i = 0; i < k; i++)
        dst[i] = row[i];
    for (uint i = k; i < SB_W; i++)
        dst[i] = ' ';
    sbHead = (sbHead + 1) % SB_LINES;
    if (sbCount < SB_LINES)
        sbCount++;
}

/// Takes the newest line out of the scrollback into dst (n characters). The line must exist.
void sbPop(char* dst, uint n) @nogc nothrow
{
    const(char)* src = sbLine(0);
    for (uint i = 0; i < n; i++)
        dst[i] = i < SB_W ? src[i] : ' ';
    sbHead = (sbHead + SB_LINES - 1) % SB_LINES;
    sbCount--;
}

/// Moves the view up (positive) or down by `lines`, to as far as there is something to see.
void scrollView(int lines) @nogc nothrow
{
    int v = cast(int)viewOff + lines;
    if (v < 0)
        v = 0;
    if (v > cast(int)sbCount)
        v = cast(int)sbCount;
    if (cast(uint)v != viewOff)
    {
        viewOff = cast(uint)v;
        dirty = true;
    }
}

void termClear() @nogc nothrow
{
    sbCount = 0;
    sbHead = 0;
    viewOff = 0;
    for (uint i = 0; i < SB_W * rows; i++)
        cells[i] = ' ';
    curX = 0;
    curY = 0;
    promptY = 0;
    dirty = true;
}

void termScroll() @nogc nothrow
{
    sbPush(cells, SB_W);
    if (viewOff > 0)
    {
        // the view stays on what it shows: the lines move up by one
        viewOff++;
        if (viewOff > sbCount)
            viewOff = sbCount;
    }
    memmove(cells, cells + SB_W, SB_W * (rows - 1));
    if (promptY > 0)
        promptY--;
    for (uint i = 0; i < SB_W; i++)
        cells[SB_W * (rows - 1) + i] = ' ';
}

/// The grid that fits in a window of w x h pixels.
uint colsFor(int w) @nogc nothrow
{
    int c = (w - PAD_W) / CELL_W;
    if (c > cast(int)SB_W)
        c = SB_W;
    return c < 1 ? 1 : cast(uint)c;
}

uint rowsFor(int h) @nogc nothrow
{
    int r = (h - PAD_H) / CELL_H;
    return r < 1 ? 1 : cast(uint)r;
}

/// Makes the grid newCols x newRows. Rows are stored SB_W characters wide whatever the window is, so
/// making the window narrower only hides the right of the lines: they are back when it is wider again.
/// What is on the grid stays at its place from the top left; but if the cursor would be below the new
/// bottom, the lines at the top go to the scrollback so that it stays in sight.
/// When the grid gets taller, lines come back from the scrollback to fill the top.
/// Does nothing if there is no memory.
void termResize(uint newCols, uint newRows) @nogc nothrow
{
    if (newRows == rows)
    {
        if (newCols != cols)
        {
            cols = newCols;
            if (curX >= cols)
                curX = cols - 1;
            dirty = true;
        }
        return;
    }
    char* fresh = cast(char*)umalloc(cast(size_t)SB_W * newRows);
    if (fresh is null)
        return;
    for (uint i = 0; i < SB_W * newRows; i++)
        fresh[i] = ' ';

    uint drop = (curY >= newRows) ? curY - newRows + 1 : 0;
    uint keepRows = (rows > drop) ? rows - drop : 0;
    if (keepRows > newRows)
        keepRows = newRows;

    for (uint r = 0; r < drop && r < rows; r++)
        sbPush(cells + r * SB_W, SB_W);

    uint pull = 0;
    if (newRows > rows)
    {
        pull = newRows - rows;
        if (pull > sbCount)
            pull = sbCount;
        for (uint k = 0; k < pull; k++)
            sbPop(fresh + (pull - 1 - k) * SB_W, SB_W);     // the newest line goes lowest
    }

    for (uint i = 0; i < keepRows * SB_W; i++)
        fresh[pull * SB_W + i] = cells[drop * SB_W + i];

    ufree(cells);
    cells = fresh;
    cols = newCols;
    rows = newRows;
    curY = curY - drop + pull;
    promptY = ((promptY > drop) ? promptY - drop : 0) + pull;
    viewOff = 0;
    if (curX >= cols)
        curX = cols - 1;
    dirty = true;
}

void termNewline() @nogc nothrow
{
    curX = 0;
    curY++;
    if (curY >= rows)
    {
        termScroll();
        curY = rows - 1;
    }
}

/// One byte of output.
void termPutChar(ubyte c) @nogc nothrow
{
    dirty = true;
    if (c == '\n')
        termNewline();
    else if (c == '\r')
        curX = 0;
    else if (c == 8)
    {
        // back one cell (over a wrapped line break too) and erase it
        if (curX > 0)
            curX--;
        else if (curY > 0)
        {
            curY--;
            curX = cols - 1;
        }
        cells[curY * SB_W + curX] = ' ';
    }
    else if (c == 9)
    {
        for (uint i = 0; i < 4; i++)
            termPutChar(' ');
    }
    else if (c == 12)
        termClear();
    else
    {
        cells[curY * SB_W + curX] = (c >= 32 && c < 127) ? cast(char)c : '?';
        curX++;
        if (curX >= cols)
            termNewline();
    }
}

void termPutString(const(char)* s) @nogc nothrow
{
    while (*s != 0)
        termPutChar(cast(ubyte)*s++);
}

void termPutUint(uint v) @nogc nothrow
{
    char[10] d;
    uint k = d.length;
    do
    {
        d[--k] = cast(char)('0' + v % 10);
        v /= 10;
    }
    while (v != 0);
    for (; k < d.length; k++)
        termPutChar(cast(ubyte)d[k]);
}

void showPrompt() @nogc nothrow
{
    if (curX != 0)
        termNewline();                  // the program's last line had no newline
    promptY = curY;
    termPutString("> ");
}

void prompt() @nogc nothrow
{
    lineLen = 0;
    showPrompt();
}

// Output of a background program arrives while the user may be typing: take the prompt and the
// line off the screen first (parkInput), and put them back below the output (unparkInput).

void parkInput() @nogc nothrow
{
    if (busy || parked)
        return;
    for (uint i = promptY * SB_W; i < (curY + 1) * SB_W; i++)
        cells[i] = ' ';
    curX = 0;
    curY = promptY;
    parked = true;
    dirty = true;
}

void unparkInput() @nogc nothrow
{
    if (!parked)
        return;
    parked = false;
    showPrompt();
    for (uint i = 0; i < lineLen; i++)
        termPutChar(cast(ubyte)line[i]);
}

/// "[id] text" at the cursor, which must be at the start of a line.
void printJob(uint id, const(char)* text) @nogc nothrow
{
    termPutChar('[');
    termPutUint(id);
    termPutString("] ");
    termPutString(text);
    termPutChar('\n');
}

/// The same for a message that comes at any time (a background program has ended): on a line of
/// its own, without disturbing the command line.
void notifyJob(uint id, const(char)* text) @nogc nothrow
{
    parkInput();
    if (busy && curX != 0)
        termNewline();
    printJob(id, text);
}

// Drawing

void drawGlyph(char c, int px, int py) @nogc nothrow
{
    immutable int gx = (cast(int)c % ATLAS_COLS) * GLYPH_W;
    immutable int gy = (cast(int)c / ATLAS_COLS) * GLYPH_H;

    for (int y = 0; y < GLYPH_H; y++)
    {
        for (int x = 0; x < GLYPH_W; x++)
        {
            immutable uint a = font.getPixel(gx + x, gy + y) >>> 24;  // coverage
            if (a == 0)                      // fully transparent: leave background
                continue;
            if (a == 255)                    // fully opaque: no read needed
            {
                win.canvas.setPixel(px + x, py + y, COLOR_FG);
                continue;
            }
            immutable uint dst = win.canvas.getPixel(px + x, py + y);
            win.canvas.setPixel(px + x, py + y, blend(COLOR_FG, dst, a));
        }
    }
}

// result = fg * a/255 + bg * (255-a)/255, per channel
uint blend(uint fg, uint bg, uint a) @nogc nothrow pure
{
    immutable uint ia = 255 - a;
    uint result = 0;
    foreach (shift; [16, 8, 0])              // R, G, B (order doesn't matter)
    {
        immutable uint f = (fg >> shift) & 0xFF;
        immutable uint b = (bg >> shift) & 0xFF;
        result |= (((f * a + b * ia + 127) / 255) & 0xFF) << shift;
    }
    return result;                           // alpha byte left as 0
}

void render() @nogc nothrow
{
    win.canvas.clear(COLOR_BG);
    for (uint row = 0; row < rows; row++)
    {
        // the view starts viewOff lines above the grid: its first rows are scrollback lines
        const(char)* text = (row >= viewOff) ? cells + (row - viewOff) * SB_W
                                             : sbLine(viewOff - row - 1);
        for (uint col = 0; col < cols; col++)
        {
            char c = text[col];
            if (c != ' ')
                drawGlyph(c,
                          MARGIN + cast(int)(col * CELL_W),
                          MARGIN + cast(int)(row * CELL_H));
        }
    }
    if (!busy && (blinkPhase & 1) == 0 && curY + viewOff < rows)
        win.canvas.fillRect(MARGIN + cast(int)(curX * CELL_W),
                            MARGIN + cast(int)((curY + viewOff) * CELL_H + CELL_H - 3),
                            CELL_W, 2, COLOR_CURSOR);
    if (viewOff > 0)
    {
        // a thin bar at the right edge: where the view is in the scrollback and the screen
        int h = win.canvas.height - 2 * MARGIN;
        uint total = sbCount + rows;
        int th = cast(int)(cast(ulong)h * rows / total);
        if (th < 4)
            th = 4;
        int ty = cast(int)(cast(ulong)(h - th) * (sbCount - viewOff) / sbCount);
        win.canvas.fillRect(win.canvas.width - 4, MARGIN + ty, 2, th, COLOR_SCROLLBAR);
    }
    windowCommit(&win);
}

// Channel

/// Moves what the programs wrote into the grid. True when the channel is empty afterwards.
bool pump() @nogc nothrow
{
    ubyte[256] buf;
    for (uint i = 0; i < MAX_READS_PER_FRAME; i++)
    {
        long n = chRead(tty, buf.ptr, buf.length);
        if (n <= 0)
            return true;
        parkInput();
        for (long k = 0; k < n; k++)
            termPutChar(buf[cast(size_t)k]);
    }
    return false;
}

// Command line

bool isSpace(char c) @nogc nothrow
{
    return c == ' ' || c == '\t';
}

bool streq(const(char)* a, const(char)* b) @nogc nothrow
{
    while (*a != 0 && *a == *b)
    {
        a++;
        b++;
    }
    return *a == *b;
}

/// Appends the C string `s` to dst at position n (dst has room for cap bytes). New n, or cap if it did not fit.
uint appendStr(char* dst, uint cap, uint n, const(char)* s) @nogc nothrow
{
    while (*s != 0)
    {
        if (n + 1 >= cap)
            return cap;
        dst[n++] = *s++;
    }
    return n;
}

/// dst = a ~ b ~ c, as a C string. False if it does not fit.
bool joinPath(char* dst, uint cap, const(char)* a, const(char)* b, const(char)* c) @nogc nothrow
{
    uint n = appendStr(dst, cap, 0, a);
    n = appendStr(dst, cap, n, b);
    n = appendStr(dst, cap, n, c);
    if (n >= cap)
        return false;
    dst[n] = 0;
    return true;
}

bool isFile(const(char)* path) @nogc nothrow
{
    UStat st;
    return ustat(path, &st) == 0 && st.isDir == 0;
}

/// Finds the program file for a typed name. False if there is none.
bool resolve(const(char)* name, char* path) @nogc nothrow
{
    bool hasSlash = false;
    for (const(char)* p = name; *p != 0; p++)
        if (*p == '/')
            hasSlash = true;

    if (hasSlash)
        return (joinPath(path, PATH_MAX, name, "", "") && isFile(path)) ||
               (joinPath(path, PATH_MAX, name, ".elf", "") && isFile(path));
    return (joinPath(path, PATH_MAX, "/bin/", name, ".elf") && isFile(path)) ||
           (joinPath(path, PATH_MAX, "/bin/", name, "") && isFile(path));
}

void runLine() @nogc nothrow
{
    termNewline();

    // A trailing '&' means: do not wait for the program
    bool background = false;
    while (lineLen > 0 && isSpace(line[lineLen - 1]))
        lineLen--;
    if (lineLen > 0 && line[lineLen - 1] == '&')
    {
        background = true;
        lineLen--;
        while (lineLen > 0 && isSpace(line[lineLen - 1]))
            lineLen--;
    }
    line[lineLen] = 0;

    // First word: the program, the rest: its arguments
    char[NAME_MAX] name;
    uint i = 0;
    while (i < lineLen && isSpace(line[i]))
        i++;
    uint n = 0;
    while (i < lineLen && !isSpace(line[i]))
    {
        if (n + 1 < NAME_MAX)
            name[n++] = line[i];
        i++;
    }
    name[n] = 0;
    while (i < lineLen && isSpace(line[i]))
        i++;
    const(char)* args = line.ptr + i; // ends at line[lineLen] == 0

    if (n == 0)
    {
        prompt();
    }
    else if (streq(name.ptr, "exit"))
    {
        running = false;
    }
    else if (streq(name.ptr, "clear"))
    {
        termClear();
        prompt();
    }
    else if (streq(name.ptr, "cd"))
    {
        // Built in: the current directory belongs to this program, and programs started from
        // here begin in it. A separate `cd` program could only change its own.
        int r = uchdir(args[0] == 0 ? "/" : args);
        if (r != 0)
        {
            termPutString("cd: ");
            termPutString(args);
            termPutString(r == UERR_NOT_DIR ? ": not a directory\n" : ": no such directory\n");
        }
        prompt();
    }
    else if (streq(name.ptr, "help"))
    {
        termPutString("Type a program name and its arguments, then Enter.\n");
        termPutString("Programs are searched in /bin. Built-ins: help, cd, clear, exit.\n");
        termPutString("End a command with & to run it in the background.\n");
        prompt();
    }
    else
    {
        char[PATH_MAX] path;
        if (!resolve(name.ptr, path.ptr))
        {
            termPutString("No such program: ");
            termPutString(name.ptr);
            termPutChar('\n');
            prompt();
        }
        else
        {
            int id = uspawn(path.ptr, args, cast(uint)tty);
            if (id < 0)
            {
                termPutString("Could not start ");
                termPutString(path.ptr);
                termPutChar('\n');
                prompt();
            }
            else if (background)
            {
                for (uint k = 0; k < MAX_BG; k++)
                {
                    if (bgTasks[k] == 0)
                    {
                        bgTasks[k] = cast(uint)id;
                        break;
                    }
                }
                printJob(cast(uint)id, name.ptr); // the cursor is on a fresh line below the command
                prompt();
            }
            else
            {
                fgTask = cast(uint)id;
                busy = true; // service() brings the prompt back when it has ended
            }
        }
    }
}

// Events

enum int SC_HOME = 0x47; // set-1 scancodes of the keys that scroll
enum int SC_PGUP = 0x49;
enum int SC_END  = 0x4F;
enum int SC_PGDN = 0x51;

void handleKey(const(GfxEvent)* ev) @nogc nothrow
{
    if ((ev.c & GFX_MOD_SHIFT) != 0 && (ev.c & GFX_MOD_EXT) != 0)
    {
        int page = cast(int)rows - 1;
        if (ev.a == SC_PGUP)
            scrollView(page);
        else if (ev.a == SC_PGDN)
            scrollView(-page);
        else if (ev.a == SC_HOME)
            scrollView(cast(int)sbCount);
        else if (ev.a == SC_END)
            scrollView(-cast(int)sbCount);
        return;
    }
    if (busy || (ev.c & (GFX_MOD_CTRL | GFX_MOD_EXT)) != 0)
        return;
    if (viewOff != 0)
    {
        viewOff = 0;                    // typing shows the command line
        dirty = true;
    }
    int c = ev.b;
    if (c == 10 || c == 13)
        runLine();
    else if (c == 8)
    {
        if (lineLen > 0)
        {
            lineLen--;
            termPutChar(8);
        }
    }
    else if (c >= 32 && c < 127 && lineLen + 1 < LINE_MAX)
    {
        line[lineLen++] = cast(char)c;
        termPutChar(cast(ubyte)c);
    }
}

void handleEvent(const(GfxEvent)* ev) @nogc nothrow
{
    if (ev.type == GFX_EV_KEY)
        handleKey(ev);
    else if (ev.type == GFX_EV_CLOSE)
        running = false;
    else if (ev.type == GFX_EV_MOUSE)
    {
        if (ev.d != 0)
            scrollView(cast(int)ev.d * WHEEL_LINES);    // wheel up (positive) goes back in time
    }
    else if (ev.type == GFX_EV_RESIZE)
    {
        // windowPoll() has given the window its new canvas already: ev.a x ev.b is its size
        parkInput();                    // the command line is put back below, at the new width
        termResize(colsFor(ev.a), rowsFor(ev.b));
        unparkInput();
        dirty = true;
    }
}

/// Once a frame: bring in the output; when the program has ended and everything it wrote is shown, new prompt.
void service() @nogc nothrow
{
    // Asked before the output is read: a program that has ended cannot write any more, so once
    // the channel is empty after this, all of its output has been shown.
    bool fgGone = busy && !utaskalive(cast(int)fgTask);
    bool[MAX_BG] bgGone;
    for (uint k = 0; k < MAX_BG; k++)
        bgGone[k] = bgTasks[k] != 0 && !utaskalive(cast(int)bgTasks[k]);

    bool drained = pump();
    if (drained)
    {
        for (uint k = 0; k < MAX_BG; k++)
        {
            if (bgGone[k])
            {
                notifyJob(bgTasks[k], "done");
                bgTasks[k] = 0;
            }
        }
        if (fgGone)
        {
            busy = false;
            fgTask = 0;
            prompt();
        }
    }
    unparkInput();
    ulong phase = uticks() / BLINK_MS;
    if (phase != blinkPhase)
    {
        blinkPhase = phase;
        dirty = true;
    }
}

// Start

bool loadFont(const(char)* path) @nogc nothrow
{
    UStat st;
    if (ustat(path, &st) != 0 || st.size < TGAHeader.sizeof)
        return false;
    size_t len = cast(size_t)st.size;
    int f = uopen(path, O_RDONLY);
    if (f < 0)
        return false;
    ubyte* buf = cast(ubyte*)umalloc(len);
    if (buf is null)
    {
        uclose(f);
        return false;
    }
    bool ok = ureadfull(f, buf, len) == cast(long)len;
    uclose(f);
    ok = ok && loadTGA(buf[0 .. len], &fontImage);
    ufree(buf);
    if (!ok)
        return false;
    imageAsCanvas(&fontImage, &font);
    // glyphs are read from (c % 16) * 10, (c / 16) * 12: the picture must be that big for c < 128
    return font.width >= ATLAS_COLS * GLYPH_W && font.height >= 8 * GLYPH_H;
}

int main(string[] args)
{
    if (!loadFont("/etc/gterm/font.tga"))
    {
        uputs("gterm: cannot load /etc/gterm/font.tga\n");
        return 1;
    }
    if (!windowCreate(&win, WIN_W, WIN_H))
    {
        uputs("gterm: could not create a window\n");
        return 1;
    }
    if (!win.serverRunning)
        uputs("gterm: no graphics server running yet (gfx start); the window shows up when it is\n");

    // The user can resize the window, down to a few characters
    windowSetResizable(&win, true);
    windowSetSizeLimits(&win, MIN_COLS * CELL_W + PAD_W, MIN_ROWS * CELL_H + PAD_H,
                        SB_W * CELL_W + PAD_W, 0);

    tty = chCreate();
    if (tty < 0)
    {
        uputs("gterm: no output channel available\n");
        windowClose(&win);
        return 1;
    }

    cols = INIT_COLS;
    rows = INIT_ROWS;
    cells = cast(char*)umalloc(cast(size_t)SB_W * rows);
    if (cells is null)
    {
        uputs("gterm: out of memory\n");
        chClose(tty);
        windowClose(&win);
        return 1;
    }

    sb = cast(char*)umalloc(cast(size_t)SB_LINES * SB_W);   // if this fails there is no scrollback
    termClear();
    termPutString("DIOS Terminal\n");
    termPutString("Enter 'help' to list the built-in commands.\n");
    prompt();

    while (running)
    {
        GfxEvent ev;
        bool got = windowPoll(&win, &ev, 16);
        while (got)
        {
            handleEvent(&ev);
            got = windowPoll(&win, &ev, 0);
        }
        service();
        if (dirty)
        {
            render();
            dirty = false;
        }
    }

    chClose(tty); // programs still running lose their output
    windowClose(&win);
    ufree(cells);
    if (sb !is null)
        ufree(sb);
    if (fontImage.data.length > 0)
        ufree(fontImage.data.ptr);
    return 0;
}
