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
import ulib.core.io;
import ulib.core.conv;
import ulib.text.ascii;

int main(string[] args)
{
    // Check privilege level
    if (uprivGet() < PRIV_ADMIN)
    {
        if (uprivWait(PRIV_ADMIN, -1) != 1)
        {
            printFmtLn("root: permission denied. Run with privilege level 2");
            return 1;
        }
    }
    
    int r = upartSetRoot(-1);
    if (r == SETROOT_RAMFS)
    {
        printFmtLn("RAM FS is now the filesystem root");
        return 0;
    }
    
    switch(r)
    {
        case MNT_EPERM:
            printFmtLn("root: operation is not permitted. Run with privilege level 2");
            break;
        case MNT_EINVAL:
            printFmtLn("root: invalid argument(s)");
            break;
        default:
            printFmtLn("root: unknown error");
            break;
    }
    
    return 1;
}
