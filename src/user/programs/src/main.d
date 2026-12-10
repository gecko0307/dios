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

/*
 * Lists programs in /bin
 */
int main(string[] args)
{
    uint count = 0;
    
    UStat st;
    if (ustat("/bin", &st) != 0)
    {
        uprintf("No programs found in \"/bin\".\n");
        return 0;
    }
    
    uprintf("/bin:\n");
    
    int d = uopen("/bin", O_RDONLY);
    if (d != 0)
    {
        uprintf("Error opening \"/bin\": %d\n", d);
        return 1;
    }
    
    UDirent bin;
    bool scanning = true;
    while(scanning)
    {
        int r = ureaddir(d, &bin);
        if (r == 0)
            break;
        else if (r == -1)
        {
            uprintf("Error scanning \"/bin\".\n");
            return 1;
        }
        
        if (bin.isDir)
            continue;

        if (bin.name[0] == 0) // ?
            continue;

        uprintf("  %s  (%u bytes)\n", bin.name.ptr, bin.size);
    }
    
    return 0;
}
