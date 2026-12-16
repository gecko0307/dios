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
    // TODO: auto-mount all
    if (args.length < 2)
    {
        printFmtLn("Usage: mount PARTITION NAME [r|rw]");
        return 1;
    }
    
    uint partition;
    if (isNumeric(args[0][0]))
    {
        // Partition number is given
        partition = args[0].to!uint;
    }
    else
    {
        // Partition name is given
        int r = upartFind(args[0].ptr);
        if (r < 0)
        {
            printFmtLn("mount: invalid argument \"{0}\", partition number required", args[0]);
            return 1;
        }
        partition = cast(uint)r;
    }
    
    string mountPoint = args[1];
    bool rw = false;
    if (args.length >= 3)
    {
        if (args[2] == "rw")
            rw = true;
        else if (args[2] == "r" || args[2] == "ro")
            rw = false;
        else
        {
            printFmtLn("mount: invalid argument \"{0}\", specify r or rw", args[2]);
            return 1;
        }
    }
    
    // Check privilege level
    if (uprivGet() < PRIV_ADMIN)
    {
        if (uprivWait(PRIV_ADMIN, -1) != 1)
        {
            printFmtLn("mount: permission denied. Run with privilege level 2");
            return 1;
        }
    }
    
    UPartInfo partInfo;
    int r = upartInfo(partition, &partInfo);
    if (r != 0)
    {
        switch(r)
        {
            case MNT_EINVAL:
                printFmtLn("mount: partition number {0} is past the end of the table", partition);
                break;
            case MNT_EPERM:
                printFmtLn("mount: operation is not permitted. Run with privilege level 2");
                break;
            case MNT_EFAULT:
                printFmtLn("mount: invalid argument(s)");
                break;
            default:
                printFmtLn("mount: unknown error");
                break;
        }
        return 1;
    }
    
    if (partInfo.mountSlot != -1)
    {
        UMountInfo mountInfo;
        upartMountInfo(partInfo.mountSlot, &mountInfo);
        size_t nameLen = strlen(mountInfo.name.ptr);
        string name = cast(string)mountInfo.name.ptr[0..nameLen];
        printFmtLn("mount: partition {0} is already mounted as /mnt/{1}.", partition, name);
        return 1;
    }
    
    uint mountFlags = 0;
    if (rw)
        mountFlags |= MNT_WRITABLE;
    int slot = upartMount(partition, mountPoint.ptr, mountFlags);
    if (slot >= 0)
    {
        UMountInfo mountInfo;
        upartMountInfo(slot, &mountInfo);
        printFmtLn("Mounted partition {0} as /mnt/{1} {2}", partition, mountPoint, rw ? "(read-write)" : "(read-only)");
        return 0;
    }
    switch(slot)
    {
        case FS_ERR_UNREADABLE:
            printFmtLn("mount: partition {0} is not a readable exFAT or FAT32 volume.", partition);
            break;
        case FS_ERR_BAD_PARTITION:
            printFmtLn("mount: unsupported partition, or damaged disk.", partition);
            break;
        case FS_ERR_ALREADY:
            UMountInfo mountInfo;
            upartMountInfo(partInfo.mountSlot, &mountInfo);
            size_t nameLen = strlen(mountInfo.name.ptr);
            string name = cast(string)mountInfo.name.ptr[0..nameLen];
            printFmtLn("mount: partition {0} is already mounted as /mnt/{1}.", partition, name);
            break;
        case FS_ERR_NO_SLOT:
            printFmtLn("mount: too many mount points (maximum {0}).", FS_MAX_MOUNTS);
            break;
        case FS_ERR_BAD_NAME:
            printFmtLn("mount: bad mount point name. Use 1-{0} characters, no '/' or blanks.", FS_NAME_MAX - 1);
            break;
        case FS_ERR_NAME_TAKEN:
            printFmtLn("mount: the mount point \"{0}\" is already in use.", mountPoint);
            break;
        case FS_ERR_NO_WRITE:
            printFmtLn("mount: cannot mount partition {0} in read-write mode.", partition);
            break;
        case FS_ERR_IO:
            printFmtLn("mount: I/O error while preparing the volume for writing. Is the disk write-protected?");
            break;
        case MNT_EPERM:
            printFmtLn("mount: operation is not permitted. Run with privilege level 2");
            break;
        case MNT_EFAULT:
            printFmtLn("mount: invalid argument(s)");
            break;
        case MNT_EINVAL:
            printFmtLn("mount: invalid argument(s)");
            break;
        default:
            printFmtLn("mount: unknown error");
            break;
    }
    
    return 1;
}
