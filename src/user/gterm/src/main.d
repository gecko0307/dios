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
 * Text is drawn with a TrueType font: /etc/gterm/font.ttf, or Inter (the system UI font) when that is
 * missing. ASCII glyphs are rendered at start and other glyphs are cached as needed
 * (ulib.gfx.textcell, TextCellFont). The cell size follows from the font, so a monospace font is the best
 * choice; with a proportional one the characters are centered in cells as wide as a digit.
 *
 * Text output is UTF-8; '\n', '\r' (back to the start of the line), 8 (backspace), 9 (tab), and
 * 12 (clear) are handled as controls.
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
 * Left and Right arrow keys move the cursor inside the command line; characters are inserted at the
 * cursor and Backspace deletes the one before it.
 *
 * Up and Down arrow keys bring back the commands that were run (the last CMD_HISTORY of them, the same
 * one in a row is kept once): Up goes back, Down forward, and past the newest one is the line that was
 * being typed.
 *
 * Scrollback: the last HIST_SIZE bytes of lines are kept (some thousands of lines). The mouse wheel, or
 * Shift+PageUp / Shift+PageDown / Shift+Home / Shift+End, shows what is above the window; typing brings
 * the view back to the bottom. Output that arrives meanwhile does not move the view. "clear" forgets
 * all lines. A line longer than CUR_MAX bytes is split there, without breaking UTF-8 codepoints.
 *
 * Programs: while one runs in the foreground, the keys go to it: its ugetkey() returns them (the program
 * does its own echo). Ctrl+C ends it. On the command line Ctrl+C drops what was typed. Background programs
 * share the input with the foreground one, so they should not read keys.
 */

import ulib.sys.dios;
import ulib.gfx;
import ulib.text.str;
import ulib.text.utf8;

// Icon
import ldc.attributes: section;
private enum _iconData = cast(immutable(ubyte)[]) import("icon.tga");
@(section(".icon"))
immutable ubyte[_iconData.length] embeddedIcon = _iconData;

enum uint INIT_COLS = 80; // the size of the grid when the window opens
enum uint INIT_ROWS = 25;
enum int FONT_PIXEL_HEIGHT = 18; // ascent to descent of the font, in pixels; the cell size comes from it
enum int MARGIN = 6; // empty border around the text, in pixels
enum int PAD_W = 2 * MARGIN; // window width that is not for the grid
enum int PAD_H = 2 * MARGIN;
enum uint MIN_COLS = 20; // the user cannot make the window smaller than this
enum uint MIN_ROWS = 4;
enum uint HIST_SIZE = 512 * 1024; // bytes of finished lines that are kept
enum uint CMD_HISTORY = 32;       // commands that can be brought back with the Up key
enum uint CUR_MAX = 2048;         // longest line: it is split when it gets that long
enum int WHEEL_LINES = 3;  // lines per notch of the mouse wheel

enum uint COLOR_BG     = 0x00141C2C; //0x001E2D48;
enum uint COLOR_FG     = 0x00FFFFFF;
enum uint COLOR_CURSOR = 0x00FFFFFF;
enum uint COLOR_SCROLLBAR = 0x00536484;

enum uint LINE_MAX = 200; // longest command line (the kernel allows 255 bytes of arguments)
enum uint NAME_MAX = 64;
enum uint PATH_MAX = 128;

enum uint MAX_BG = 8; // background programs that are watched (more can run, but without the "done" message)

enum uint MAX_READS_PER_FRAME = 16; // 16 x 256 bytes: a chatty program must not freeze the window
enum ulong BLINK_MS = 500;

__gshared Window win;
__gshared TextCellFont cellFont;
__gshared int cellW; // distance between two characters (from the font)
__gshared int cellH; // distance between two rows
__gshared int tty = -1;

__gshared uint cols; // the size of the window in characters
__gshared uint rows;

// The text is kept as UTF-8 bytes. Finished lines are in `hist`, a ring of bytes, each line
// followed by '\n'; the oldest go first when it is full. The line being written is in `cur`.
__gshared char* hist;
__gshared uint histStart;  // where the oldest line begins
__gshared uint histLen;    // bytes used
__gshared int histRows;    // how many rows the lines in hist take at the present width
__gshared char[CUR_MAX] cur;
__gshared uint curLen;
__gshared uint curPos;     // byte offset (always at a UTF-8 codepoint boundary)
__gshared char[CUR_MAX] tmpLine;
__gshared ubyte[4] pendingUtf8;
__gshared uint pendingUtf8Len;

__gshared int viewOff;     // how many rows the view is scrolled back: 0 is the bottom
__gshared int lastTotal;   // the number of rows of all text when the view was last looked at

__gshared char[LINE_MAX] line;
__gshared uint lineLen;
__gshared uint linePos;    // where the cursor is in `line` (0..lineLen); the line is ASCII, so bytes = characters
__gshared uint promptLen;  // bytes of the prompt at the start of `cur` while the command line is shown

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

uint utf8CodepointCount(const(char)* text, uint byteCount) @nogc nothrow
{
    uint count = 0;
    for (uint i = 0; i < byteCount; ++i)
        if ((cast(ubyte)text[i] & 0xC0) != 0x80)
            count++;
    return count;
}

uint histCodepointCount(uint offset, uint byteCount) @nogc nothrow
{
    uint count = 0;
    for (uint i = 0; i < byteCount; ++i)
        if ((cast(ubyte)histAt(offset + i) & 0xC0) != 0x80)
            count++;
    return count;
}

/// How many rows a line of n codepoints takes (an empty line takes one).
int rowsOf(uint n) @nogc nothrow
{
    return n == 0 ? 1 : cast(int)((n + cols - 1) / cols);
}

/// The line being written takes the rows its text needs, and the one where the cursor is: after
/// a full row the cursor is already on the next one.
int curRows() @nogc nothrow
{
    int a = rowsOf(utf8CodepointCount(cur.ptr, curLen));
    int b = cast(int)(utf8CodepointCount(cur.ptr, curPos) / cols) + 1;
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
    histRows -= rowsOf(histCodepointCount(0, n));
    histStart = (histStart + n + 1) % HIST_SIZE;
    histLen -= n + 1;
}

/// Keeps a finished line of n UTF-8 bytes.
void pushHist(const(char)* text, uint n) @nogc nothrow
{
    while (histLen + n + 1 > HIST_SIZE)
        evictOldest();
    for (uint i = 0; i < n; i++)
        hist[(histStart + histLen + i) % HIST_SIZE] = text[i];
    hist[(histStart + histLen + n) % HIST_SIZE] = '\n';
    histLen += n + 1;
    histRows += rowsOf(utf8CodepointCount(text, n));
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
        histRows += rowsOf(histCodepointCount(o, n));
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
    int c = (w - PAD_W) / cellW;
    return c < 1 ? 1 : cast(uint)c;
}

uint rowsFor(int h) @nogc nothrow
{
    int r = (h - PAD_H) / cellH;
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

uint utf8SequenceLength(ubyte lead) @nogc nothrow
{
    if (lead <= 0x7F)
        return 1;
    if (lead >= 0xC2 && lead <= 0xDF)
        return 2;
    if (lead >= 0xE0 && lead <= 0xEF)
        return 3;
    if (lead >= 0xF0 && lead <= 0xF4)
        return 4;
    return 0;
}

void termPutCodepoint(int c) @nogc nothrow
{
    dirty = true;
    if (c == '\n')
        termNewline();
    else if (c == '\r')
        curPos = 0;
    else if (c == 8)
    {
        // Back up over one complete UTF-8 codepoint.
        if (curPos > 0)
        {
            uint start = curPos - 1;
            while (start > 0 && (cast(ubyte)cur[start] & 0xC0) == 0x80)
                start--;
            uint oldLen = curPos - start;
            if (curPos == curLen)
            {
                curLen = start;
                curPos = start;
            }
            else
            {
                memmove(cur.ptr + start + 1, cur.ptr + curPos, curLen - curPos);
                curLen = curLen - oldLen + 1;
                cur[start] = ' ';
                curPos = start + 1;
            }
        }
    }
    else if (c == 9)
    {
        for (uint i = 0; i < 4; i++)
            termPutCodepoint(' ');
    }
    else if (c == 12)
        termClear();
    else
    {
        if (c < 32 || (c >= 0x7F && c <= 0x9F) ||
            c > 0x10FFFF || (c >= 0xD800 && c <= 0xDFFF))
            c = 0xFFFD;

        char[4] encoded;
        uint encodedLen;
        if (c <= 0x7F)
        {
            encoded[0] = cast(char)c;
            encodedLen = 1;
        }
        else if (c <= 0x7FF)
        {
            encoded[0] = cast(char)(0xC0 | (c >> 6));
            encoded[1] = cast(char)(0x80 | (c & 0x3F));
            encodedLen = 2;
        }
        else if (c <= 0xFFFF)
        {
            encoded[0] = cast(char)(0xE0 | (c >> 12));
            encoded[1] = cast(char)(0x80 | ((c >> 6) & 0x3F));
            encoded[2] = cast(char)(0x80 | (c & 0x3F));
            encodedLen = 3;
        }
        else
        {
            encoded[0] = cast(char)(0xF0 | (c >> 18));
            encoded[1] = cast(char)(0x80 | ((c >> 12) & 0x3F));
            encoded[2] = cast(char)(0x80 | ((c >> 6) & 0x3F));
            encoded[3] = cast(char)(0x80 | (c & 0x3F));
            encodedLen = 4;
        }

        uint oldLen = 0;
        if (curPos < curLen)
        {
            oldLen = utf8SequenceLength(cast(ubyte)cur[curPos]);
            if (oldLen == 0 || curPos + oldLen > curLen)
                oldLen = 1;
        }
        uint newLen = curLen - oldLen + encodedLen;
        if (newLen > CUR_MAX)
        {
            termNewline();
            oldLen = 0;
            newLen = encodedLen;
        }
        if (curPos + oldLen < curLen)
            memmove(cur.ptr + curPos + encodedLen, cur.ptr + curPos + oldLen,
                    curLen - curPos - oldLen);
        for (uint i = 0; i < encodedLen; ++i)
            cur[curPos + i] = encoded[i];
        curLen = newLen;
        curPos += encodedLen;
        if (curLen >= CUR_MAX)
            termNewline();
    }
}

/// One ASCII control or character; UTF-8 output uses termPutUtf8Bytes.
void termPutChar(ubyte c) @nogc nothrow
{
    termPutCodepoint(c);
}

void termPutString(const(char)* s) @nogc nothrow
{
    uint len = 0;
    while (s[len] != 0)
        len++;

    UTF8Decoder decoder;
    decoder.input = cast(string)s[0..len];
    while (true)
    {
        int codepoint = decoder.decodeNext();
        if (codepoint == UTF8_END)
            break;
        termPutCodepoint(codepoint == UTF8_ERROR ? 0xFFFD : codepoint);
    }
}

void termPutDString(string s) @nogc nothrow
{
    uint len = cast(uint)s.length;

    UTF8Decoder decoder;
    decoder.input = cast(string)s[0..len];
    while (true)
    {
        int codepoint = decoder.decodeNext();
        if (codepoint == UTF8_END)
            break;
        termPutCodepoint(codepoint == UTF8_ERROR ? 0xFFFD : codepoint);
    }
}

void termPutUtf8Bytes(const(ubyte)* bytes, size_t length, bool flush) @nogc nothrow
{
    ubyte[260] input;
    size_t inputOffset = 0;
    do
    {
        size_t chunkLength = length - inputOffset;
        if (chunkLength > 256)
            chunkLength = 256;
        size_t available = pendingUtf8Len + chunkLength;
        for (size_t i = 0; i < pendingUtf8Len; ++i)
            input[i] = pendingUtf8[i];
        for (size_t i = 0; i < chunkLength; ++i)
            input[pendingUtf8Len + i] = bytes[inputOffset + i];
        pendingUtf8Len = 0;

        size_t i = 0;
        while (i < available)
        {
            uint sequenceLength = utf8SequenceLength(input[i]);
            if (sequenceLength == 0)
            {
                termPutCodepoint(0xFFFD);
                i++;
                continue;
            }

            if (i + sequenceLength > available)
            {
                bool validPrefix = true;
                for (size_t j = i + 1; j < available; ++j)
                    if ((input[j] & 0xC0) != 0x80)
                        validPrefix = false;
                if (!flush && validPrefix)
                {
                    pendingUtf8Len = cast(uint)(available - i);
                    for (uint j = 0; j < pendingUtf8Len; ++j)
                        pendingUtf8[j] = input[i + j];
                    break;
                }
                termPutCodepoint(0xFFFD);
                i = available;
                continue;
            }

            bool valid = true;
            for (uint j = 1; j < sequenceLength; ++j)
                if ((input[i + j] & 0xC0) != 0x80)
                    valid = false;
            if (!valid)
            {
                termPutCodepoint(0xFFFD);
                i++;
                continue;
            }

            UTF8Decoder decoder;
            decoder.input = cast(string)input[i..i + sequenceLength];
            int codepoint = decoder.decodeNext();
            termPutCodepoint(codepoint == UTF8_ERROR ? 0xFFFD : codepoint);
            i += sequenceLength;
        }

        inputOffset += chunkLength;
    }
    while (inputOffset < length);
}

void termFlushUtf8() @nogc nothrow
{
    termPutUtf8Bytes(null, 0, true);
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
    promptLen = curLen;
}

void prompt() @nogc nothrow
{
    lineLen = 0;
    linePos = 0;
    showPrompt();
}

/// Shows the command line (`line`) after the prompt, with the cursor at linePos.
void redrawLine() @nogc nothrow
{
    if (parked)
        return;                         // unparkInput() draws it when the output is done
    curLen = promptLen;
    for (uint i = 0; i < lineLen; i++)
        cur[curLen++] = line[i];
    curPos = promptLen + linePos;
    dirty = true;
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
    redrawLine();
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

/// Draws a UTF-8 line whose first row is row `top` of all the text; first is the row
/// of all the text that is at the top of the window.
void drawLine(const(char)* text, uint len, int top, int nrows, int first) @nogc nothrow
{
    UTF8Decoder decoder;
    decoder.input = cast(string)text[0..len];
    uint cell = 0;
    while (true)
    {
        int codepoint = decoder.decodeNext();
        if (codepoint == UTF8_END)
            break;
        if (codepoint == UTF8_ERROR || codepoint > 0x10FFFF)
            codepoint = 0xFFFD;

        int row = cast(int)(cell / cols);
        if (row >= nrows)
            break;
        int vr = top + row;
        if (vr >= first && vr < first + cast(int)rows && codepoint != ' ')
        {
            textCellFontDraw(&cellFont, &win.canvas, codepoint,
                             MARGIN + cast(int)((cell % cols) * cellW),
                             MARGIN + (vr - first) * cellH, COLOR_FG);
        }
        cell++;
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
        int r = rowsOf(histCodepointCount(q, n));
        vr -= r;
        for (uint i = 0; i < n; i++)
            tmpLine[i] = histAt(q + i);
        drawLine(tmpLine.ptr, n, vr, r, first);
        pos = q;
    }

    uint cursorCell = utf8CodepointCount(cur.ptr, curPos);
    int cy = histRows + cast(int)(cursorCell / cols) - first;
    if (!busy && (blinkPhase & 1) == 0 && cy >= 0 && cy < cast(int)rows)
        win.canvas.fillRect(MARGIN + cast(int)((cursorCell % cols) * cellW),
                            MARGIN + cy * cellH + cellH - 3,
                            cellW, 2, COLOR_CURSOR);
    if (viewOff > 0)
    {
        // a thin bar at the right edge: where the view is in all the text
        int h = win.canvas.height - 2 * MARGIN;
        int mx = total - cast(int)rows;
        int th = cast(int)(cast(ulong)h * rows / total);
        if (th < 4)
            th = 4;
        int ty = cast(int)(cast(ulong)(h - th) * (mx - viewOff) / mx);
        win.canvas.fillRect(win.canvas.width - 3, MARGIN + ty, 2, th, COLOR_SCROLLBAR);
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
        termPutUtf8Bytes(buf.ptr, cast(size_t)n, false);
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
    lineLen = 0;
    for (uint i = 0; i < n && lineLen + 1 < LINE_MAX; i++)
        line[lineLen++] = text[i];
    linePos = lineLen;
    redrawLine();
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
            termPutString(r == FW_ERR_NOT_DIR ? ": not a directory\n" : ": no such directory\n");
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
enum int SC_LEFT  = 0x4B;
enum int SC_RIGHT = 0x4D;

/// A key press as ugetkey() of a program returns it: ASCII (Enter = 10) or KEY_*; -1 for none.
int programKey(const(GfxEvent)* ev) @nogc nothrow
{
    if ((ev.c & GFX_MOD_EXT) != 0)
    {
        switch (ev.a)
        {
            case 0x1C: return 10;
            case 0x35: return '/';
            case SC_UP:   return KEY_UP;
            case SC_DOWN: return KEY_DOWN;
            case SC_LEFT:  return KEY_LEFT;
            case SC_RIGHT: return KEY_RIGHT;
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
            linePos = 0;
            cmdPos = cmdCount;
            showPrompt();
        }
        return;
    }
    if (busy)
    {
        // The running program reads keys through the channel.
        int code = programKey(ev);
        int scancode = ev.a | (((ev.c & GFX_MOD_EXT) != 0) ? 0x100 : 0);
        if (code >= 0 || scancode != 0)
        {
            if (code >= 0 && viewOff != 0)
            {
                viewOff = 0;
                dirty = true;
            }
            chSendKeyEvent(tty, code, scancode);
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
    if (!busy && (ev.c & (GFX_MOD_EXT | GFX_MOD_CTRL | GFX_MOD_SHIFT)) == GFX_MOD_EXT &&
        (ev.a == SC_LEFT || ev.a == SC_RIGHT))
    {
        if (viewOff != 0)
        {
            viewOff = 0;
            dirty = true;
        }
        if (ev.a == SC_LEFT && linePos > 0)
            linePos--;
        else if (ev.a == SC_RIGHT && linePos < lineLen)
            linePos++;
        redrawLine();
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
        if (linePos > 0)
        {
            memmove(line.ptr + linePos - 1, line.ptr + linePos, lineLen - linePos);
            linePos--;
            lineLen--;
            redrawLine();
        }
    }
    else if (c >= 32 && c < 127 && lineLen + 1 < LINE_MAX)
    {
        memmove(line.ptr + linePos + 1, line.ptr + linePos, lineLen - linePos);
        line[linePos++] = cast(char)c;
        lineLen++;
        redrawLine();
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
        bool allProgramsGone = !busy || fgGone;
        for (uint k = 0; k < MAX_BG; k++)
            if (bgTasks[k] != 0 && !bgGone[k])
                allProgramsGone = false;
        if (allProgramsGone)
            termFlushUtf8();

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

/// Loads the terminal font and renders its glyphs; sets the cell size. The font file itself is not
/// needed afterwards.
bool loadFont() @nogc nothrow
{
    TextFont face;
    bool ok = textFontLoad(&face, "/etc/gterm/font.ttf".ptr) ||
              textFontLoad(&face, "/etc/fonts/JetBrainsMono/JetBrainsMono-Medium.ttf".ptr);
    if (!ok)
        return false;
    ok = textCellFontBuild(&cellFont, &face, FONT_PIXEL_HEIGHT);
    textFontDispose(&face);
    if (!ok)
        return false;
    cellW = cellFont.cellWidth;
    cellH = cellFont.cellHeight;
    return true;
}

int main(string[] args)
{
    if (!loadFont())
    {
        uputs("gterm: cannot load a TrueType font (/etc/gterm/font.ttf, /etc/fonts/JetBrainsMono/JetBrainsMono-Medium.ttf)\n");
        return 1;
    }
    if (!windowCreate(&win, cast(uint)(INIT_COLS * cellW + PAD_W),
                            cast(uint)(INIT_ROWS * cellH + PAD_H)))
    {
        uputs("gterm: could not create a window\n");
        return 1;
    }
    windowSetTitle(&win, "GTerm");
    if (!win.serverRunning)
        uputs("gterm: no graphics server running yet (gfx start); the window shows up when it is\n");

    // The user can resize the window, down to a few characters
    windowSetResizable(&win, true);
    windowSetSizeLimits(&win, cast(uint)(MIN_COLS * cellW + PAD_W),
                        cast(uint)(MIN_ROWS * cellH + PAD_H), 0, 0);

    windowSetOpacity(&win, 230);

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
    if (args.length > 0)
    {
        String command;
        scope(exit) command.free();
        foreach (i, arg; args)
        {
            if (i > 0)
                command.append(" ");

            bool hasSpace = false;
            foreach (c; arg)
                if (c == ' ' || c == '\t')
                    hasSpace = true;

            if (hasSpace)
                command.append("\"");
            command.append(arg);
            if (hasSpace)
                command.append("\"");
        }
        setLine(command.ptr, cast(uint)command.length);
        runLine();
    }
    else
    {
        termPutString("GTerm - DIOS Terminal\n");
        termPutString("Enter 'help' to list the built-in commands.\n");
        prompt();
    }
    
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

    if (busy)
        utaskkill(cast(int)fgTask);
    
    chClose(tty); // programs still running lose their output
    windowClose(&win);
    ufree(hist);
    textCellFontDispose(&cellFont);
    return 0;
}
