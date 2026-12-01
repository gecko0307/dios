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
 * into rows of characters: 80x25 to begin with, and as many as fit when the user resizes the window.
 *
 * Bytes GTerm understands: printable ASCII, '\n', '\r' (back to the start of the line), 8 (backspace),
 * 9 (tab), 12 (clear).
 *
 * Usage: type a program name with arguments and press Enter.
 * Programs are looked up as /bin/<name>.elf, /bin/<name>; a name with a '/' is used as given
 * (".elf" is tried too). Built-in commands: help, cd, clear, exit.
 *
 * A command ending with '&' runs in the background: the prompt comes back at once, and the
 * program's output appears above the line being typed. "[ID] done" is shown when it ends.
 * Without '&' the prompt waits for the program.
 *
 * Text is kept as lines (what is between two '\n'), not as a grid. A line is cut into rows of as many
 * characters as the window is wide only to show it, so when the window is resized the lines wrap again
 * at the new width: nothing is cut off, and lines that were wrapped are joined again.
 *
 * Up and Down arrow keys bring back the commands that were run (the last CMD_HISTORY of them, the same
 * one in a row is kept once): Up goes back, Down forward, and past the newest one is the line that was
 * being typed.
 *
 * Scrollback: the last HIST_SIZE bytes of lines are kept (some thousands of lines). The mouse wheel, or
 * Shift+PageUp / Shift+PageDown / Shift+Home / Shift+End, shows what is above the window; typing brings
 * the view back to the bottom. Output that arrives meanwhile does not move the view. "clear" forgets
 * all lines. A line longer than CUR_MAX characters is split there.
 *
 * Programs: while one runs in the foreground, the keys go to it: its ugetkey() returns them (the program
 * does its own echo). Ctrl+C ends it. On the command line Ctrl+C drops what was typed. Background programs
 * share the input with the foreground one, so they should not read keys.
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
enum uint HIST_SIZE = 512 * 1024; // bytes of finished lines that are kept
enum uint CMD_HISTORY = 32;       // commands that can be brought back with the Up key
enum uint CUR_MAX = 2048;         // longest line: it is split when it gets that long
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

__gshared uint cols; // the size of the window in characters
__gshared uint rows;

// The text. Finished lines are in `hist`, a ring of bytes, each line followed by '\n'; the oldest go first
// when it is full. The line that is being written, and where the cursor is in it, is `cur`.
__gshared char* hist;
__gshared uint histStart;  // where the oldest line begins
__gshared uint histLen;    // bytes used
__gshared int histRows;    // how many rows the lines in hist take at the present width
__gshared char[CUR_MAX] cur;
__gshared uint curLen;
__gshared uint curPos;     // 0..curLen: where the next character goes
__gshared char[CUR_MAX] tmpLine;

__gshared int viewOff;     // how many rows the view is scrolled back: 0 is the bottom
__gshared int lastTotal;   // the number of rows of all text when the view was last looked at

__gshared char[LINE_MAX] line;
__gshared uint lineLen;

__gshared char[LINE_MAX * CMD_HISTORY] cmds; // the commands that were run, the oldest first
__gshared uint[CMD_HISTORY] cmdLens;
__gshared uint cmdCount;
__gshared uint cmdPos;                       // the command shown on the line; cmdCount: the line being typed
__gshared char[LINE_MAX] draft;              // the line being typed, while an older command is shown
__gshared uint draftLen;

__gshared bool running = true;
__gshared bool busy; // a program is running: no command line until it has ended
__gshared uint fgTask; // task id of the program the prompt waits for (when busy)
__gshared uint[MAX_BG] bgTasks; // task ids of the background programs, 0 = free slot
__gshared bool parked; // the command line is taken off the screen while output is printed
__gshared bool dirty = true;
__gshared ulong blinkPhase;

// Text

/// How many rows a line of n characters takes (an empty line takes one).
int rowsOf(uint n) @nogc nothrow
{
    return n == 0 ? 1 : cast(int)((n + cols - 1) / cols);
}

/// The line being written takes the rows its text needs, and the one where the cursor is: after
/// a full row the cursor is already on the next one.
int curRows() @nogc nothrow
{
    int a = rowsOf(curLen);
    int b = cast(int)(curPos / cols) + 1;
    return a > b ? a : b;
}

int totalRows() @nogc nothrow
{
    return histRows + curRows();
}

char histAt(uint offset) @nogc nothrow
{
    return hist[(histStart + offset) % HIST_SIZE];
}

void evictOldest() @nogc nothrow
{
    uint n = 0;
    while (histAt(n) != '\n')
        n++;
    histRows -= rowsOf(n);
    histStart = (histStart + n + 1) % HIST_SIZE;
    histLen -= n + 1;
}

/// Keeps a finished line of n characters.
void pushHist(const(char)* text, uint n) @nogc nothrow
{
    while (histLen + n + 1 > HIST_SIZE)
        evictOldest();
    for (uint i = 0; i < n; i++)
        hist[(histStart + histLen + i) % HIST_SIZE] = text[i];
    hist[(histStart + histLen + n) % HIST_SIZE] = '\n';
    histLen += n + 1;
    histRows += rowsOf(n);
}

void recountRows() @nogc nothrow
{
    histRows = 0;
    uint o = 0;
    while (o < histLen)
    {
        uint n = 0;
        while (histAt(o + n) != '\n')
            n++;
        histRows += rowsOf(n);
        o += n + 1;
    }
}

/// The view follows what it shows when text is added below it; and stays inside the text.
void syncView() @nogc nothrow
{
    int t = totalRows();
    if (viewOff > 0)
        viewOff += t - lastTotal;
    lastTotal = t;
    int mx = t > cast(int)rows ? t - cast(int)rows : 0;
    if (viewOff > mx)
        viewOff = mx;
    if (viewOff < 0)
        viewOff = 0;
}

/// Moves the view up (positive) or down by `lines` rows, as far as there is something to see.
void scrollView(int lines) @nogc nothrow
{
    syncView();
    int t = totalRows();
    int mx = t > cast(int)rows ? t - cast(int)rows : 0;
    int v = viewOff + lines;
    if (v > mx)
        v = mx;
    if (v < 0)
        v = 0;
    if (v != viewOff)
    {
        viewOff = v;
        dirty = true;
    }
}

void termClear() @nogc nothrow
{
    histStart = 0;
    histLen = 0;
    histRows = 0;
    curLen = 0;
    curPos = 0;
    viewOff = 0;
    lastTotal = 0;
    dirty = true;
}

/// The grid that fits in a window of w x h pixels.
uint colsFor(int w) @nogc nothrow
{
    int c = (w - PAD_W) / CELL_W;
    return c < 1 ? 1 : cast(uint)c;
}

uint rowsFor(int h) @nogc nothrow
{
    int r = (h - PAD_H) / CELL_H;
    return r < 1 ? 1 : cast(uint)r;
}

/// The window is newCols x newRows characters now: lines wrap at the new width.
void termResize(uint newCols, uint newRows) @nogc nothrow
{
    if (newCols != cols)
    {
        cols = newCols;
        recountRows();
    }
    rows = newRows;
    viewOff = 0;
    dirty = true;
}

/// Ends the line being written.
void termNewline() @nogc nothrow
{
    uint n = curLen;
    while (n > 0 && cur[n - 1] == ' ')
        n--;                            // blanks at the end are not worth keeping (nor wrapping)
    pushHist(cur.ptr, n);
    curLen = 0;
    curPos = 0;
}

/// One byte of output.
void termPutChar(ubyte c) @nogc nothrow
{
    dirty = true;
    if (c == '\n')
        termNewline();
    else if (c == '\r')
        curPos = 0;
    else if (c == 8)
    {
        // back one character and erase it
        if (curPos > 0)
        {
            curPos--;
            if (curPos + 1 == curLen)
                curLen--;
            else
                cur[curPos] = ' ';
        }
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
        char ch = (c >= 32 && c < 127) ? cast(char)c : '?';
        if (curPos < curLen)
            cur[curPos] = ch;
        else
            cur[curLen++] = ch;
        curPos++;
        if (curLen >= CUR_MAX)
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
    if (curLen != 0)
        termNewline();                  // the program's last line had no newline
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
    curLen = 0;                         // the line being written is the prompt and what was typed
    curPos = 0;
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
    if (busy && curLen != 0)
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

/// Draws a line of len characters whose first row is row `top` of all the text; first is the row
/// of all the text that is at the top of the window.
void drawLine(const(char)* text, uint len, int top, int nrows, int first) @nogc nothrow
{
    for (int k = 0; k < nrows; k++)
    {
        int vr = top + k;
        if (vr < first || vr >= first + cast(int)rows)
            continue;
        uint from = cast(uint)k * cols;
        uint to = from + cols;
        if (to > len)
            to = len;
        for (uint i = from; i < to; i++)
        {
            if (text[i] != ' ')
                drawGlyph(text[i],
                          MARGIN + cast(int)((i - from) * CELL_W),
                          MARGIN + (vr - first) * CELL_H);
        }
    }
}

void render() @nogc nothrow
{
    syncView();
    win.canvas.clear(COLOR_BG);

    // The window shows `rows` rows of all the text: from the top while it is shorter than that, else the
    // last ones, less the ones the view is scrolled back by.
    int total = totalRows();
    int first = total > cast(int)rows ? total - cast(int)rows - viewOff : 0;

    drawLine(cur.ptr, curLen, histRows, curRows(), first);

    // The finished lines, from the newest back up to the top of the window
    uint pos = histLen;
    int vr = histRows;
    while (pos > 0 && vr > first)
    {
        uint le = pos - 1;              // the '\n' that ends the line
        uint q = le;
        while (q > 0 && histAt(q - 1) != '\n')
            q--;
        uint n = le - q;
        int r = rowsOf(n);
        vr -= r;
        for (uint i = 0; i < n; i++)
            tmpLine[i] = histAt(q + i);
        drawLine(tmpLine.ptr, n, vr, r, first);
        pos = q;
    }

    int cy = histRows + cast(int)(curPos / cols) - first;
    if (!busy && (blinkPhase & 1) == 0 && cy >= 0 && cy < cast(int)rows)
        win.canvas.fillRect(MARGIN + cast(int)((curPos % cols) * CELL_W),
                            MARGIN + cy * CELL_H + CELL_H - 3,
                            CELL_W, 2, COLOR_CURSOR);
    if (viewOff > 0)
    {
        // a thin bar at the right edge: where the view is in all the text
        int h = win.canvas.height - 2 * MARGIN;
        int mx = total - cast(int)rows;
        int th = cast(int)(cast(ulong)h * rows / total);
        if (th < 4)
            th = 4;
        int ty = cast(int)(cast(ulong)(h - th) * (mx - viewOff) / mx);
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

/// Remembers the line that is about to be run.
void cmdAdd() @nogc nothrow
{
    uint n = lineLen;
    while (n > 0 && isSpace(line[n - 1]))
        n--;
    cmdPos = cmdCount;                  // what the Up key shows next is the newest command again
    if (n == 0)
        return;
    if (cmdCount > 0 && cmdLens[cmdCount - 1] == n)
    {
        bool same = true;
        for (uint i = 0; i < n; i++)
            if (cmds[(cmdCount - 1) * LINE_MAX + i] != line[i])
                same = false;
        if (same)
            return;
    }
    if (cmdCount == CMD_HISTORY)
    {
        memmove(cmds.ptr, cmds.ptr + LINE_MAX, LINE_MAX * (CMD_HISTORY - 1));
        for (uint i = 1; i < CMD_HISTORY; i++)
            cmdLens[i - 1] = cmdLens[i];
        cmdCount--;
    }
    for (uint i = 0; i < n; i++)
        cmds[cmdCount * LINE_MAX + i] = line[i];
    cmdLens[cmdCount] = n;
    cmdCount++;
    cmdPos = cmdCount;
}

/// Replaces what is typed on the command line with text.
void setLine(const(char)* text, uint n) @nogc nothrow
{
    while (lineLen > 0)
    {
        lineLen--;
        termPutChar(8);
    }
    for (uint i = 0; i < n && lineLen + 1 < LINE_MAX; i++)
    {
        line[lineLen++] = text[i];
        termPutChar(cast(ubyte)text[i]);
    }
}

/// Up (dir < 0) or Down (dir > 0) was pressed.
void cmdStep(int dir) @nogc nothrow
{
    if (dir < 0)
    {
        if (cmdPos == 0)
            return;
        if (cmdPos == cmdCount)
        {
            for (uint i = 0; i < lineLen; i++)
                draft[i] = line[i];
            draftLen = lineLen;
        }
        cmdPos--;
        setLine(cmds.ptr + cmdPos * LINE_MAX, cmdLens[cmdPos]);
    }
    else
    {
        if (cmdPos >= cmdCount)
            return;
        cmdPos++;
        if (cmdPos == cmdCount)
            setLine(draft.ptr, draftLen);
        else
            setLine(cmds.ptr + cmdPos * LINE_MAX, cmdLens[cmdPos]);
    }
}

void runLine() @nogc nothrow
{
    cmdAdd();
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
enum int SC_UP   = 0x48;
enum int SC_DOWN = 0x50;

/// A key press as ugetkey() of a program returns it: ASCII (Enter = 10) or KEY_*; -1 for none.
int programKey(const(GfxEvent)* ev) @nogc nothrow
{
    if ((ev.c & GFX_MOD_EXT) != 0)
    {
        switch (ev.a)
        {
            case SC_UP:   return KEY_UP;
            case SC_DOWN: return KEY_DOWN;
            case 0x4B:    return KEY_LEFT;
            case 0x4D:    return KEY_RIGHT;
            case SC_HOME: return KEY_HOME;
            case SC_END:  return KEY_END;
            case 0x53:    return KEY_DELETE;
            default:      return -1;
        }
    }
    int c = ev.b;
    if (c == 13)
        return 10;
    return c > 0 ? c : -1;
}

void handleKey(const(GfxEvent)* ev) @nogc nothrow
{
    if ((ev.c & GFX_MOD_SHIFT) != 0 && (ev.c & GFX_MOD_EXT) != 0)
    {
        int page = cast(int)rows - 1;
        bool scrolled = true;
        if (ev.a == SC_PGUP)
            scrollView(page);
        else if (ev.a == SC_PGDN)
            scrollView(-page);
        else if (ev.a == SC_HOME)
            scrollView(1 << 30);
        else if (ev.a == SC_END)
            scrollView(-(1 << 30));
        else
            scrolled = false;           // another Shift+key: for the program, if there is one
        if (scrolled)
            return;
    }
    if ((ev.c & (GFX_MOD_CTRL | GFX_MOD_EXT)) == GFX_MOD_CTRL && ev.b == 3)
    {
        // Ctrl+C: ends the program that is running; on the command line it drops what was typed
        if (viewOff != 0)
        {
            viewOff = 0;
            dirty = true;
        }
        if (curLen != 0)
            termNewline();
        termPutString("^C\n");
        if (busy)
            utaskkill(cast(int)fgTask);     // service() sees that it is gone and brings the prompt back
        else
        {
            lineLen = 0;
            cmdPos = cmdCount;
            showPrompt();
        }
        return;
    }
    if (busy)
    {
        // The running program reads keys with ugetkey(): they are sent to it through the channel
        int code = programKey(ev);
        if (code >= 0)
        {
            if (viewOff != 0)
            {
                viewOff = 0;
                dirty = true;
            }
            chSendKey(tty, code);       // (dropped if the program does not read: its input is full)
        }
        return;
    }
    if (!busy && (ev.c & (GFX_MOD_EXT | GFX_MOD_CTRL | GFX_MOD_SHIFT)) == GFX_MOD_EXT &&
        (ev.a == SC_UP || ev.a == SC_DOWN))
    {
        if (viewOff != 0)
        {
            viewOff = 0;
            dirty = true;
        }
        cmdStep(ev.a == SC_UP ? -1 : 1);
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
        termResize(colsFor(ev.a), rowsFor(ev.b));   // the lines, the command line too, wrap again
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
    windowSetTitle(&win, "GTerm");
    if (!win.serverRunning)
        uputs("gterm: no graphics server running yet (gfx start); the window shows up when it is\n");

    // The user can resize the window, down to a few characters
    windowSetResizable(&win, true);
    windowSetSizeLimits(&win, MIN_COLS * CELL_W + PAD_W, MIN_ROWS * CELL_H + PAD_H,
                        0, 0);

    tty = chCreate();
    if (tty < 0)
    {
        uputs("gterm: no output channel available\n");
        windowClose(&win);
        return 1;
    }

    cols = INIT_COLS;
    rows = INIT_ROWS;
    hist = cast(char*)umalloc(HIST_SIZE);
    if (hist is null)
    {
        uputs("gterm: out of memory\n");
        chClose(tty);
        windowClose(&win);
        return 1;
    }

    termClear();
    termPutString("GTerm - DIOS Terminal\n");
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
    ufree(hist);
    if (fontImage.data.length > 0)
        ufree(fontImage.data.ptr);
    return 0;
}
