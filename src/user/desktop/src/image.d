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
module image;

import ulib.logger;
import ulib.sys.dios;
import ulib.gfx;

bool loadImage(string path, ImageBGRA* img)
{
    UStat st;
    if (ustat(path.ptr, &st) != 0)
    {
        logError("Cannot open \"{0}\"\n", path);
        return false;
    }
    
    size_t len = st.size;
    if (len < TGAHeader.sizeof)
    {
        logError("\"{0}\" is not a TGA file or corrupted", path);
        return false;
    }
    
    int file = uopen(path.ptr, O_RDONLY);
    if (file < 0)
    {
        logError("Cannot open \"{0}\"\n", path);
        return false;
    }
    
    ubyte* buf = cast(ubyte*)umalloc(len);
    if (buf is null)
    {
        logError("Failed to allocate {0} byte(s)", len);
        return false;
    }
    
    scope(exit)
    {
        if (buf !is null)
            ufree(buf);
    }
    
    long bytesRead = ureadfull(file, buf, len);
    if (bytesRead != cast(long)len)
    {
        logError("Failed to read \"{0}\", got {1} bytes instead of {2}", path, bytesRead, len);
        return false;
    }
    
    uclose(file);
    
    ubyte[] input = buf[0..len];
    
    if (!loadTGA(input, img))
    {
        logError("Failed to decode \"{0}\"\n", path);
        return 1;
    }
    
    ufree(buf);
    buf = null;
    
    return true;
}
