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
module links;

import ulib.logger;
import ulib.sys.dios;
import ulib.gfx;
import ulib.text.str;
import ulib.text.utils;
import ulib.container.array;
import elf;
import wallpaper;

enum uint DESKLINKS_CELL_WIDTH = 120;
enum uint DESKLINKS_CELL_HEIGHT = 120;

enum uint DESKLINKS_CELL_CLICK_AREA_W = 80;
enum uint DESKLINKS_CELL_CLICK_AREA_H = 80;
enum uint DESKLINKS_CELL_CLICK_AREA_X = DESKLINKS_CELL_WIDTH / 2 - DESKLINKS_CELL_CLICK_AREA_W / 2;
enum uint DESKLINKS_CELL_CLICK_AREA_Y = DESKLINKS_CELL_HEIGHT / 2 - DESKLINKS_CELL_CLICK_AREA_H / 2 + 10;

struct DeskLinkIcon
{
    ImageBGRA image;
}

struct DeskLinkCell
{
    String label;
    String command;
    int iconId = -1;
    uint x;
    uint y;
    bool selected = false;
}

struct DeskLinksGrid
{
    uint width;  // num cells horizontally
    uint height; // num cells vertically
    Array!DeskLinkCell cells;
    Array!DeskLinkIcon icons;
    uint nextCellX;
    uint nextCellY;
    bool filled = false;
}

struct Rect
{
    int x;
    int y;
    int width;
    int height;
}

/*
 * Cells whose appearance changed and that have to be redrawn. A single click can change two cells:
 * the one that lost the selection and the one that got it.
 * rects[i] is filled by deskLinksRedraw(): the area of the desktop surface that was rewritten for
 * cells[i], to be passed to windowCommitRect().
 */
struct DeskLinksDirty
{
    size_t[2] cells;
    Rect[2] rects;
    uint count;

    void add(size_t index)
    {
        for (uint i = 0; i < count; i++)
        {
            if (cells[i] == index)
                return;
        }
        if (count < cells.length)
        {
            cells[count] = index;
            count++;
        }
    }
}

__gshared DeskLinksGrid deskLinksGrid;

// A redrawn area is composed off-screen first. It is a few cells wide at most (a label wider than
// that is clipped when the cell is redrawn alone) and exactly one cell high.
private enum uint DESKLINKS_SCRATCH_CELLS = 5;
private enum uint DESKLINKS_SCRATCH_W = DESKLINKS_SCRATCH_CELLS * DESKLINKS_CELL_WIDTH;
private enum uint DESKLINKS_SCRATCH_H = DESKLINKS_CELL_HEIGHT;
private __gshared uint[DESKLINKS_SCRATCH_W * DESKLINKS_SCRATCH_H] _scratchPixels;

void deskLinksInit(GfxInfo* gfxInfo)
{
    deskLinksGrid.width = gfxInfo.width / DESKLINKS_CELL_WIDTH;
    deskLinksGrid.height = gfxInfo.height / DESKLINKS_CELL_HEIGHT;
    deskLinksGrid.nextCellX = 0;
    deskLinksGrid.nextCellY = 0;
    deskLinksGrid.filled = false;
}

void deskLinksRelease()
{
    foreach(ref cell; deskLinksGrid.cells.data)
    {
        cell.label.free();
        cell.command.free();
    }
    deskLinksGrid.cells.free();
    
    foreach(ref icon; deskLinksGrid.icons.data)
    {
        if (icon.image.data.length)
            ufree(icon.image.data.ptr);
    }
    deskLinksGrid.icons.free();
    
    deskLinksGrid.nextCellX = 0;
    deskLinksGrid.nextCellY = 0;
    deskLinksGrid.filled = false;
}

int deskLinksAddIcon(ImageBGRA* image)
{
    DeskLinkIcon icon;
    icon.image = *image;
    deskLinksGrid.icons.append(icon);
    return cast(int)(deskLinksGrid.icons.length - 1);
}

bool deskLinkGetIconFromElf(string path, int* id)
{
    int fd = uopen(path.ptr, O_RDONLY);
    logFmt(LogLevel.Debug, "ELF file {0}: {1}", path, fd);
    if (fd < 0)
        return false;
    scope(exit)
    {
        if (fd >= 0)
            uclose(fd);
    }
    
    UStat stat;
    if (ufstat(fd, &stat) < 0)
        return false;
    
    logFmt(LogLevel.Debug, "Size: {0}", stat.size);
    
    if (stat.size == 0)
        return false;
    
    size_t size = stat.size;
    ubyte* buffer = cast(ubyte*)umalloc(size);
    if (buffer is null)
        return false;
    scope(exit)
    {
        if (buffer !is null)
            ufree(buffer);
    }
    
    size_t bytesRead = ureadfull(fd, buffer, size);
    logFmt(LogLevel.Debug, "Bytes read: {0}", bytesRead);
    if (bytesRead != cast(long)size)
        return false;
    
    const(ubyte)[] tgaBytes = findElf64Section(buffer[0..size]); // look up ".icon" section by default
    
    ImageBGRA img;
    if (!loadTGA(tgaBytes, &img))
    {
        logFmt(LogLevel.Debug, "Failed to load icon TGA");
        return false;
    }
    
    if (img.width != 48 || img.height != 48)
    {
        logFmt(LogLevel.Debug, "Icon is not 48x48");
        ufree(img.data.ptr);
        return false;
    }
    
    *id = deskLinksAddIcon(&img);
    logFmt(LogLevel.Debug, "Icon added");
    return true;
}

size_t deskLinksAddCell(string label, string command, int iconId)
{
    DeskLinkCell cell;
    cell.label = String(label);
    cell.command = String(command);
    cell.x = deskLinksGrid.nextCellX;
    cell.y = deskLinksGrid.nextCellY;
    cell.iconId = iconId;
    deskLinksGrid.nextCellX++;
    if (deskLinksGrid.nextCellX == deskLinksGrid.width)
    {
        deskLinksGrid.nextCellY++;
        deskLinksGrid.nextCellX = 0;
    }
    if (deskLinksGrid.nextCellY == deskLinksGrid.height)
        deskLinksGrid.filled = true;
    deskLinksGrid.cells.append(cell);
    return deskLinksGrid.cells.length - 1;
}

bool deskLinkParseLinkFile(string filename, string path)
{
    int iconId = -1;
    int fd = uopen(path.ptr, O_RDONLY);
    if (fd < 0)
        return false;
    scope(exit)
    {
        if (fd >= 0)
            uclose(fd);
    }
    
    UStat stat;
    if (ufstat(fd, &stat) < 0)
        return false;
    
    if (stat.size == 0)
        return false;
    
    size_t size = stat.size;
    char* buffer = cast(char*)umalloc(size);
    if (buffer is null)
        return false;
    scope(exit)
    {
        if (buffer !is null)
            ufree(buffer);
    }
    
    size_t bytesRead = ureadfull(fd, buffer, size);
    if (bytesRead != cast(long)size)
        return false;
    
    string command = strip(cast(string)buffer[0..size]);
    
    if (command.endsWith(".elf"))
    {
        String elfPath = String(command);
        UStat st;
        if (ustat(elfPath.ptr, &st) == 0)
        {
            logFmt(LogLevel.Debug, "Link: {0}", elfPath);
            deskLinkGetIconFromElf(elfPath, &iconId);
            logFmt(LogLevel.Debug, "Icon ID: {0}", iconId);
        }
        else
            logFmt(LogLevel.Debug, "File {0} doesn't exist", elfPath);
        elfPath.free();
        
        string label = filename[0..$-5]; // strip ".link" extension
        deskLinksAddCell(label, command, iconId);
        
        return true;
    }
    else
        return false;
}

// Enumerate *.link files in the given directory
void deskLinksScan(string directory)
{
    UStat st;
    if (ustat(directory.ptr, &st) != 0)
        return;
    int d = uopen(directory.ptr, O_RDONLY);
    UDirent entry;
    bool scanning = true;
    while(scanning)
    {
        int r = ureaddir(d, &entry);
        if (r == 0 || r == -1)
            break;
        if (entry.isDir || entry.name[0] == 0)
            continue;
        auto namePtr = entry.name.ptr;
        auto len = strlen(namePtr);
        string name = cast(string)namePtr[0..len];
        if (name.endsWith(".link"))
        {
            String linkPath = String(directory);
            linkPath ~= "/";
            linkPath ~= name;
            deskLinkParseLinkFile(name, linkPath);
            linkPath.free();
        }
    }
}

// Draw all cells on top of whatever is on the canvas (initial draw, resize)
void deskLinksDrawCells(Canvas* canvas, TextFont* font)
{
    textSetHeight(16, 16);
    foreach(ref cell; deskLinksGrid.cells.data)
    {
        deskLinksDrawCell(canvas, font, cell, 0, 0);
    }
}

// Draw one cell. (originX, originY) is the screen position of the canvas' top left pixel, so the
// same code serves the desktop surface (0, 0) and a scratch buffer covering a part of it.
private void deskLinksDrawCell(Canvas* canvas, TextFont* font, ref DeskLinkCell cell, int originX, int originY)
{
    int x = cast(int)(cell.x * DESKLINKS_CELL_WIDTH) - originX;
    int y = cast(int)(cell.y * DESKLINKS_CELL_HEIGHT) - originY;
    
    int iconX = x + DESKLINKS_CELL_WIDTH / 2 - 48 / 2;
    int iconY = y + DESKLINKS_CELL_HEIGHT / 2 - 48 / 2;
    
    if (cell.selected)
    {
        // Draw a selection highlight under the link
        canvas.fillRect(
            x + DESKLINKS_CELL_CLICK_AREA_X,
            y + DESKLINKS_CELL_CLICK_AREA_Y,
            DESKLINKS_CELL_CLICK_AREA_W,
            DESKLINKS_CELL_CLICK_AREA_H,
            0x00203A5A);
    }
    
    if (cell.iconId >= 0 && cell.iconId < deskLinksGrid.icons.length)
    {
        // Draw an icon
        auto icon = &deskLinksGrid.icons.data[cell.iconId];
        canvas.blitImage(&icon.image, iconX, iconY);
    }
    else
    {
        // TODO: use default link icon
        canvas.fillRect(iconX, iconY, 48, 48, 0x000000FF);
    }
    
    // Draw label
    int labelWidth = textMeasure(font, cell.label);
    int textX = x + DESKLINKS_CELL_WIDTH / 2 - labelWidth / 2;
    int textY = iconY + 48 + 8;
    if (!cell.selected)
        textDraw(font, canvas, cell.label, textX + 1, textY + 1, 0x00000000); // shadow
    textDraw(font, canvas, cell.label, textX, textY, 0x00FFFFFF);
}

/*
 * The screen area that has to be rewritten when `cell` changes: its grid cell, widened to whole
 * grid cells on each side if the label sticks out (and to the shadow, 1 px). Whole cells, so that
 * icons of the neighbours that fall into the area are inside it entirely and are never cut.
 * Returns false if nothing of it is on the screen.
 */
private bool deskLinkRedrawArea(ref DeskLinkCell cell, TextFont* font, int screenWidth, int screenHeight, Rect* area)
{
    enum int W = DESKLINKS_CELL_WIDTH;
    enum int H = DESKLINKS_CELL_HEIGHT;
    
    int cellX = cast(int)(cell.x * W);
    int cellY = cast(int)(cell.y * H);
    int left = cellX;
    int right = cellX + W;
    
    int labelWidth = textMeasure(font, cell.label);
    int textX = cellX + W / 2 - labelWidth / 2;
    if (textX < left)
        left = textX;
    if (textX + labelWidth + 1 > right)
        right = textX + labelWidth + 1;
    
    if (left < 0)
        left = 0;
    left = (left / W) * W;
    right = ((right + W - 1) / W) * W;
    if (right > screenWidth)
        right = screenWidth;
    
    // Does not fit the scratch buffer: keep the cell itself, drop the far end of the label
    if (right - left > cast(int)DESKLINKS_SCRATCH_W)
    {
        right = left + cast(int)DESKLINKS_SCRATCH_W;
        if (right < cellX + W)
        {
            right = cellX + W;
            left = right - cast(int)DESKLINKS_SCRATCH_W;
        }
        if (right > screenWidth)
            right = screenWidth;
    }
    
    int bottom = cellY + H;
    if (bottom > screenHeight)
        bottom = screenHeight;
    if (right <= left || bottom <= cellY)
        return false;
    
    area.x = left;
    area.y = cellY;
    area.width = right - left;
    area.height = bottom - cellY;
    return true;
}

/*
 * Redraw the cells listed in `dirty` and nothing else.
 *
 * Each area is composed in a private buffer (wallpaper first, then every cell that touches it, in
 * the same order as a full redraw) and copied to the desktop surface in one go, so the surface never
 * holds a half-drawn state, and the work is proportional to the area, not to the screen.
 * The result is pixel-identical to wallpaperDraw() + deskLinksDrawCells() followed by cropping.
 *
 * On return dirty.rects[0 .. dirty.count] are the areas to commit; dirty.count is lowered if an
 * area was entirely off-screen.
 */
void deskLinksRedraw(Canvas* desktop, TextFont* font, ref DeskLinksDirty dirty)
{
    textSetHeight(16, 16);
    int screenWidth = desktop.width;
    int screenHeight = desktop.height;
    
    uint kept = 0;
    for (uint n = 0; n < dirty.count; n++)
    {
        size_t index = dirty.cells[n];
        if (index >= deskLinksGrid.cells.length)
            continue;
        
        Rect area;
        if (!deskLinkRedrawArea(deskLinksGrid.cells.data[index], font, screenWidth, screenHeight, &area))
            continue;
        
        Canvas scratch;
        scratch.pixels = _scratchPixels.ptr;
        scratch.width = area.width;
        scratch.height = area.height;
        scratch.stride = area.width;
        
        wallpaperDrawRegion(&scratch, area.x, area.y, cast(uint)screenWidth, cast(uint)screenHeight);
        foreach(ref other; deskLinksGrid.cells.data)
        {
            Rect otherArea;
            if (!deskLinkRedrawArea(other, font, screenWidth, screenHeight, &otherArea))
                continue;
            if (otherArea.x >= area.x + area.width || otherArea.x + otherArea.width <= area.x ||
                otherArea.y >= area.y + area.height || otherArea.y + otherArea.height <= area.y)
                continue;
            deskLinksDrawCell(&scratch, font, other, area.x, area.y);
        }
        
        // One pass over the surface: this is the only moment it is written
        for (int row = 0; row < area.height; row++)
        {
            uint* dst = desktop.pixels + cast(size_t)(area.y + row) * desktop.stride + area.x;
            const(uint)* src = scratch.pixels + cast(size_t)row * scratch.stride;
            for (int col = 0; col < area.width; col++)
                dst[col] = src[col];
        }
        
        dirty.cells[kept] = index;
        dirty.rects[kept] = area;
        kept++;
    }
    dirty.count = kept;
}

private bool deskLinkHit(ref DeskLinkCell cell, int mouseX, int mouseY)
{
    int x = cast(int)(cell.x * DESKLINKS_CELL_WIDTH + DESKLINKS_CELL_CLICK_AREA_X);
    int y = cast(int)(cell.y * DESKLINKS_CELL_HEIGHT + DESKLINKS_CELL_CLICK_AREA_Y);
    return mouseX >= x && mouseX < x + cast(int)DESKLINKS_CELL_CLICK_AREA_W &&
           mouseY >= y && mouseY < y + cast(int)DESKLINKS_CELL_CLICK_AREA_H;
}

// Select the cell under the cursor, deselect the rest (a click on empty desktop clears the selection).
// Returns true if some cell changed; those are listed in `dirty`.
bool deskLinksSingleClick(int mouseX, int mouseY, ref DeskLinksDirty dirty)
{
    dirty.count = 0;
    foreach(i, ref cell; deskLinksGrid.cells.data)
    {
        bool hit = deskLinkHit(cell, mouseX, mouseY);
        if (cell.selected != hit)
        {
            cell.selected = hit;
            dirty.add(i);
        }
    }
    return dirty.count > 0;
}

// Launch the program under the cursor and deselect it. A double click on empty desktop deselects
// everything. Returns true if some cell changed; those are listed in `dirty`.
bool deskLinksDoubleClick(int mouseX, int mouseY, ref DeskLinksDirty dirty)
{
    dirty.count = 0;
    foreach(i, ref cell; deskLinksGrid.cells.data)
    {
        if (!deskLinkHit(cell, mouseX, mouseY))
        {
            if (cell.selected)
            {
                cell.selected = false;
                dirty.add(i);
            }
            continue;
        }
        if (cell.selected)
        {
            cell.selected = false;
            dirty.add(i);
        }
        int pid = uspawn(cell.command.ptr, "", STDOUT_INHERIT);
        if (pid == -1)
            logFmt(LogLevel.Error, "Failed to run {0}. Program is not installed", cell.command);
    }
    return dirty.count > 0;
}
