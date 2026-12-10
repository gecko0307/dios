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

import ulib.sys.dios;
import ulib.gfx;
import ulib.text.str;
import ulib.text.utils;
import ulib.container.array;
import elf;

enum uint DESKLINKS_CELL_WIDTH = 120;
enum uint DESKLINKS_CELL_HEIGHT = 120;

struct DeskLinkIcon
{
    ImageBGRA image;
}

struct DeskLinkCell
{
    String label;
    String command;
    size_t iconId;
    uint x;
    uint y;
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

__gshared DeskLinksGrid deskLinksGrid;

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

size_t deskLinksAddIcon(ImageBGRA* image)
{
    DeskLinkIcon icon;
    icon.image = *image;
    deskLinksGrid.icons.append(icon);
    return deskLinksGrid.icons.length - 1;
}

size_t deskLinkGetIconFromElf(string path)
{
    // TODO
    return 0;
}

size_t deskLinksAddCell(string label, string command, size_t iconId)
{
    DeskLinkCell cell;
    cell.label = String(label);
    cell.command = String(command);
    cell.x = deskLinksGrid.nextCellX;
    cell.y = deskLinksGrid.nextCellY;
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
    size_t iconId = 0;
    int fd = uopen(path.ptr, O_RDONLY);
    if (fd < 0)
        return false;
    UStat stat;
    if (ufstat(fd, &stat) < 0)
        return false;
    if (stat.size == 0)
        return false;
    size_t size = stat.size;
    char* buffer = cast(char*)umalloc(size);
    scope(exit)
        ufree(buffer);
    ureadfull(fd, buffer, size);
    uclose(fd);
    
    string command = cast(string)buffer[0..size];
    //uprintf("Link: %s\n", command.ptr);
    
    // TODO: strip white characters
    if (command.endsWith(".elf"))
    {
        UStat st;
        if (ustat(command.ptr, &st) == 0)
        {
            iconId = deskLinkGetIconFromElf(command);
        }
    }
    
    string label = filename[0..$-5]; // strip ".link" extension
    deskLinksAddCell(label, command, iconId);
    return true;
}

void deskLinksScan(string directory)
{
    // Enumerate *.link files in the given directory
    UStat st;
    if (ustat(directory.ptr, &st) == 0)
    {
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
}

void deskLinksDrawCells(Canvas* canvas, TextFont* font)
{
    textSetHeight(16, 16);
    foreach(ref cell; deskLinksGrid.cells.data)
    {
        deskLinksDrawCell(canvas, font, cell);
    }
}

private void deskLinksDrawCell(Canvas* canvas, TextFont* font, ref DeskLinkCell cell)
{
    uint x = cell.x * deskLinksGrid.width;
    uint y = cell.y * deskLinksGrid.height;
    
    uint iconX = DESKLINKS_CELL_WIDTH / 2 - 48 / 2;
    uint iconY = DESKLINKS_CELL_HEIGHT / 2 - 48 / 2;
    
    canvas.fillRect(x + iconX, y + iconY, 48, 48, 0x000000FF);
    int labelWidth = textMeasure(font, cell.label);
    uint textX = DESKLINKS_CELL_WIDTH / 2 - labelWidth / 2;
    uint textY = iconY + 48 + 16;
    textDraw(font, canvas, cell.label, textX + 1, textY + 1, 0x00000000); // shadow
    textDraw(font, canvas, cell.label, textX, textY, 0x00FFFFFF);
}

