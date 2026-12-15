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
import ulib.libc.string;
import ulib.text.ascii;

int main(string[] args)
{
    if (args.length < 1)
    {
        printFmtLn("Usage: umount PARTITION|NAME");
        return 1;
    }
    
    string name = args[0];
    
    // Check privilege level
    if (uprivGet() < PRIV_ADMIN)
    {
        if (uprivWait(PRIV_ADMIN, -1) != 1)
        {
            printFmtLn("umount: permission denied. Run with privilege level 2");
            return 1;
        }
    }
    
    int slot = -1;
    
    // Try to find <name> in mount points
    UMountInfo mountInfo;
    foreach(s; 0..FS_MAX_MOUNTS)
    {
        int r = upartMountInfo(s, &mountInfo);
        if (memcmp(mountInfo.name.ptr, name.ptr, name.length) == 0)
            slot = s;
    }
    
    if (slot == -1)
    {
        // Try to find <name> in mounted partitions
        int partition = upartFind(name.ptr);
        if (partition >= 0)
        {
            UPartInfo partInfo;
            int r = upartInfo(cast(uint)partition, &partInfo);
            if (r != 0)
                slot = partInfo.mountSlot;
        }
    }
    
    if (slot == -1)
    {
        printFmtLn("umount: \"{0}\" is not a partition name or a mount point", name);
        return 1;
    }
    
    int r = upartUnmount(slot);
    if (r == 0)
    {
        printFmtLn("Unmounted /mnt/{0}", name);
        return 0;
    }
    else switch(r)
    {
        case FS_ERR_NOT_MOUNTED:
            printFmtLn("umount: \"{0}\" is not mounted", name);
            break;
        case MNT_EBUSY:
            printFmtLn("umount: /mnt/{0} is root, cannot unmount. Unroot it first", name);
            break;
        case MNT_EPERM:
            printFmtLn("umount: operation is not permitted. Run with privilege level 2");
            break;
        case MNT_EINVAL:
            printFmtLn("umount: invalid argument(s)");
            break;
        default:
            printFmtLn("umount: unknown error");
            break;
    }
    
    return 1;
}
