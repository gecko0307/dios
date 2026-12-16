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

int main(string[] args)
{
    if (args.length < 2)
    {
        printFmtLn("Usage: remount NAME r|rw");
        return 1;
    }
    
    string name = args[0];
    
    bool rw = false;
    if (args[1] == "rw")
        rw = true;
    else if (args[1] == "r" || args[1] == "ro")
        rw = false;
    else
    {
        printFmtLn("remount: invalid argument \"{0}\", specify r or rw", args[1]);
        return 1;
    }
    
    // Check privilege level
    if (uprivGet() < PRIV_ADMIN)
    {
        if (uprivWait(PRIV_ADMIN, -1) != 1)
        {
            printFmtLn("remount: permission denied. Run with privilege level 2");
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
        {
            if (mountInfo.flags & MNT_ROOT)
            {
                printFmtLn("remount: \"{0}\" is root, cannot remount. Unroot it first", name);
                return 1;
            }
            slot = s;
            break;
        }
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
        printFmtLn("remount: \"{0}\" is not a partition name or a mount point", name);
        return 1;
    }
    
    uint mountFlags = 0;
    if (rw)
        mountFlags |= MNT_WRITABLE;
    int r = upartRemount(slot, mountFlags);
    if (r == slot)
    {
        printFmtLn("Remounted \"{0}\" {1}", name, rw ? "read-write" : "read-only");
        return 0;
    }
    
    switch(r)
    {
        case FS_ERR_NOT_MOUNTED:
            printFmtLn("remount: \"{0}\" is not mounted", name);
            break;
        case FS_ERR_NO_WRITE:
            printFmtLn("remount: cannot remount \"{0}\" in read-write mode.", name);
            break;
        case FS_ERR_IO:
            printFmtLn("remount: I/O error while preparing the volume for writing. Is the disk write-protected?");
            break;
        case MNT_EPERM:
            printFmtLn("remount: operation is not permitted. Run with privilege level 2");
            break;
        case MNT_EINVAL:
            printFmtLn("remount: invalid argument(s)");
            break;
        default:
            printFmtLn("remount: unknown error");
            break;
    }
    
    return 1;
}
