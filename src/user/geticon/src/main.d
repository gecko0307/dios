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

import ulib.sys.dios;
import elf;

int main(string[] args)
{
    if (args.length == 0)
    {
        uprintf("usage: geticon FILE\n");
        return 1;
    }
    
    string path = args[0];
    
    UStat st;
    if (ustat(path.ptr, &st) != 0)
    {
        uprintf("geticon: cannot open \"%s\"\n", path.ptr);
        return 1;
    }
    
    if (st.size == 0)
    {
        uprintf("geticon: corrupted file or not an ELF64 binary\n");
        return 1;
    }

    int file = uopen(path.ptr, O_RDONLY);
    if (file < 0)
    {
        uprintf("geticon: cannot open \"%s\"\n", path.ptr);
        return 1;
    }
    
    size_t len = st.size;
    
    ubyte* buf = cast(ubyte*)umalloc(len);
    if (buf is null)
    {
        uprintf("geticon: failed to allocate %d byte(s)\n", len);
        return 1;
    }
    
    scope(exit)
    {
        if (buf !is null)
            ufree(buf);
    }
    
    long bytesRead = ureadfull(file, buf, len);
    if (bytesRead != cast(long)len)
    {
        uprintf("geticon: failed to read \"%s\"\n", path.ptr);
        return 1;
    }
    
    uclose(file);
    
    ubyte[] elfData = buf[0..len];
    
    const(ubyte)[] tgaBytes = findElf64Section(elfData); // looks up ".icon" by default
    if (tgaBytes.length)
    {
        int outFile = uopen("icon.tga".ptr, O_WRONLY | O_CREATE | O_TRUNC);
        if (outFile < 0)
        {
            uprintf("geticon: cannot open \"icon.tga\"\n");
            return 1;
        }
        ufwrite(outFile, tgaBytes.ptr, tgaBytes.length);
        uclose(outFile);
    }
    else
    {
        uprintf("geticon: no icon found in the input file\n");
    }
    return 0;
}
