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
import ulib.text.utils;

/// `out_` needs 10 bytes: "1A2B-3C4D" and the NUL.
void formatVolumeId(uint id, char* out_) @nogc nothrow
{
    immutable char[16] hex = "0123456789ABCDEF";
    uint k = 0;
    for (int shift = 28; shift >= 0; shift -= 4)
    {
        out_[k++] = hex[(id >> shift) & 0xF];
        if (shift == 16)
            out_[k++] = '-';
    }
    out_[k] = 0;
}

int main(string[] args)
{
    uint numDevices = ublkDeviceCount();
    if (numDevices == 0)
    {
        printLn("No disks found");
        return 0;
    }
    
    string diskNameFilter;
    if (args.length > 0)
        diskNameFilter = args[0];
    
    uint numPartitions = upartCount();
    
    foreach(deviceId; 0..numDevices)
    {
        UBlockDeviceInfo devInfo;
        if (ublkDeviceInfo(deviceId, &devInfo) == 0 && devInfo.present)
        {
            string name = cast(string)devInfo.name[0..strlen(devInfo.name.ptr)];
            if (diskNameFilter.length > 0 && !name.startsWith(diskNameFilter))
                continue;
            
            string model = cast(string)devInfo.model[0..strlen(devInfo.model.ptr)];
            printFmtLn("Device {0}: {1}: {2}, {3} MiB, {4}-byte sectors",
                deviceId, name, model,
                (devInfo.sectors * devInfo.sectorSize) >> 20,
                devInfo.sectorSize);
            
            uint partsShown = 0;
            foreach(p; 0..numPartitions)
            {
                UPartInfo partInfo;
                if (upartInfo(p, &partInfo) == 0)
                {
                    if (partInfo.deviceId != deviceId)
                        continue;
                    
                    partsShown++;
                    
                    char[10] volIdText;
                    formatVolumeId(partInfo.volumeId, volIdText.ptr);
                    
                    string kind = cast(string)partInfo.kind[0..strlen(partInfo.kind.ptr)];
                    printFmt("  Partition {0}: start {1}, {2} MiB, {3}, VolumeID {4}",
                        partInfo.number, partInfo.startLba,
                        (partInfo.sectors * partInfo.sectorSize) >> 20,
                        kind, cast(string)volIdText[0..9]);
                    if (partInfo.mountSlot == -1)
                    {
                        print("\n");
                        continue;
                    }
                    
                    UMountInfo mountInfo;
                    if (upartMountInfo(cast(uint)partInfo.mountSlot, &mountInfo) == 0)
                    {
                        string mountPoint = cast(string)mountInfo.name[0..strlen(mountInfo.name.ptr)];
                        bool writable = cast(bool)(mountInfo.flags & MNT_WRITABLE);
                        bool isRoot = cast(bool)(mountInfo.flags & MNT_ROOT);
                        printFmtLn("  <- mounted as /mnt/{0} {1} {2}",
                            mountPoint,
                            writable? "(read-write)" : "(read-only)",
                            isRoot? "(root)" : "");
                    }
                }
            }
            
            if (partsShown == 0)
                printLn("  [no partitions found]");
        }
    }
    
    return 0;
}
