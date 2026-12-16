# DIOS Virtual Filesystem

DIOS implements a virtual filesystem conceptually analogous to Unix filesystem. The root is `/`. The following standard directories are used:

- `/bin` - contains programs. These are system services and utilities provided with the OS. Programs in DIOS are ELF64 binaries with `*.elf` extension. Extension can be omitted when run from the shell, so all programs in `/bin` are treated as system commands, like in Unix.
- `/boot` - contains boot files: the kernel and the bootloader for BIOS.
- `/EFI` - contains the bootloader binary for UEFI.
- `/etc` - contains data and configuration files used by the programs:
  - `/etc/desktop` - data used by the desktop manager;
  - `/etc/gfxd` - data used by the graphics server;
  - `/etc/gterm` - data used by the GTerm terminal;
  - `/etc/minigl` - data used by MiniGL demo.
- `/home` - user's home folder, contains custom files.
  - `/home/desktop` - desktop shortcuts (`*.link` files);
  - `/home/scripts` - contains example GScript3 scripts.
- `/kernel` - contains optional files used by the kernel.
  - `/kernel/init.ss` script, if exists, is executed automatically at system startup. It usually launches core services. You can place your own commands here;
  - `/kernel/timezone.txt` - a plain text file that defines the system timezone as a signed offset from UTC in minutes. For example, for UTC+3 this file should say `180`. A missing or invalid file defaults to `0`, meaning that the reported local time will be in UTC.
- `/lib` - contains libraries.
- `/log` - contains log files.
- `/mnt` - virtual directory that contains mount points for disk partitions (e.g. `/mnt/sata0p1`, `/mnt/usb0p1`).

The initial, in-memory root filesystem (RAM FS) is loaded from a TAR archive (`/boot/rootfs.tar`) provided by the bootloader. You can put any custom files to this archive to make them available to the kernel immediately after the boot, before any storage devices are mounted.

After successfull startup, the kernel finds its own boot volume through Limine and makes it the root. If that fails, the kernel will continue running with the RAM FS. Only a bare minimum of the system will be available in that case.

## Partitions, Volumes and Mount Points

For versatility reasons, all computer storage media such as hard drives and solid-state drives are treated by the operating system as a set of regions called partitions. Partition is an isolated part of the disk that can have its own file system. DIOS recognizes GPT and MBR partition tables which are the most common on PC. GPT is a modern UEFI standard, and MBR is a legacy BIOS standard.

A "volume" is a logical representation of a physical partition in the system. For example, the first partition on a SATA disk at port 0 is a volume `sata0p1`. Currently supported interface names are `sata` and `usb`. NVMe and IDE are not supported.

Unlike Unix, DIOS doesn't represent disks as device files.

For a volume to be accessed, it must be mounted. Mounting means creating a virtual directory (a mount point) under `/mnt` that becomes a root of a given partition. For example, the following command mounts `sata0p1` as `/mnt/satadisk1` with read-write access:

```
mount sata0p1 satadisk1 rw
```

## Functions

`int uopen(const(char)* path, int flags)`

`long uread(int fd, void* buf, size_t n)`

`long ureadfull(int fd, void* buf, size_t len)`

`long ufwrite(int fd, const(void)* buf, size_t n)`

`int uclose(int fd)`

`long useek(int fd, long offset, int whence)`

`int ustat(const(char)* path, UStat* st)`

`int ufstat(int fd, UStat* st)`

`int ureaddir(int fd, UDirent* e)`

`long ugetcwd(char* buf, size_t n)`

`int uunlink(const(char)* path)`

`int umkdir(const(char)* path)`

`int urmdir(const(char)* path)`

`int urename(const(char)* from, const(char)* to)`

`int uchdir(const(char)* path)`

`long urealpath(const(char)* path, char* buf, size_t n)`

`void utargetpath(const(char)* src, const(char)* dst, char* out_, size_t cap)`

`void usync()`

`const(char)* uerrstr(int err)`

`void uperror(const(char)* what, const(char)* path, int err)`

`int upartInfo(uint index, UPartInfo* partInfo)`

`int upartMountInfo(uint slot, UMountInfo* mountInfo)`

`int upartMount(uint part, const(char)* name, ulong flags)`

`int upartUnmount(int slot)`

`int upartRemount(int slot, ulong flags)`

`int upartSetRoot(int slot)`

`int upartFind(const(char)* name)`
