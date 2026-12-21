# DIOS Live Installation

DIOS can be installed on a SATA disk while running in the live USB mode. This is currently a manual task that is not meant for beginners. Don't try it unless you fully understand what you are doing.

**Warning! Install DIOS at your own risk! The system is experimental and unstable.**

**Warning! This process may change in the future.**

## Part 1. Preparing the Disk

List all available SATA disks and choose one:

```
disk sata
```

Usually it is the first disk, `sata0`. If it is already in use, unmount it:

```
umount sata0p1
```

The next step depends on which firmware your system has: UEFI or BIOS. Warning: the following commands will **erase the disk's existing partitions**.

### Formatting the disk for UEFI

Create a GPT partition table:

```
ptable sata0 gpt yes
```

Add a primary FAT32 partition (that will be seen to the system as `sata0p1`):

```
padd sata0 rest esp
mkfs sata0p1 DIOS yes
```

### Formatting the disk for BIOS

BIOS path is a bit more complicated because it requires a separate boot partition.

Create an MBR partition table:

```
ptable sata0 mbr yes
```

Add a 1 MiB BIOS boot partition (that will be seen to the system as `sata0p1`):

```
padd sata0 1 data
```

Install Limine boot code (`limine-bios-hdd.bin`) to the BIOS boot partition:

```
makebootable sata0 sata0p1 yes
```

Add a primary FAT32 partition (that will be seen to the system as `sata0p2`):

```
padd sata0 rest data
mkfs sata0p2 DIOS yes
```

## Part 2. Copying the System

Mount the primary partition in read/write mode:

```
mount sata0p1 sata0p1 rw
```

**Note**: for BIOS, use `sata0p2` instead of `sata0p1`.

Copy the system from the boot media to the primary partition:

```
copytree / /mnt/sata0p1
```

You can make it the root and check that the files were copied, just in case:

```
rmount sata0p1 rw
ls /
```

The console should print something like

```
2026-11-28     <DIR>  bin
2026-11-28     <DIR>  etc
2026-11-28     <DIR>  home
2026-11-28     <DIR>  kernel
2026-11-28     <DIR>  lib
2026-11-28     <DIR>  boot
2026-11-28     <DIR>  EFI
1980-00-00     <DIR>  mnt
0 file(s), 8 dir(s)
```

Remove the USB boot media and reboot:

```
reboot
```

Enter the BIOS/UEFI options and set the disk as the first boot device.
