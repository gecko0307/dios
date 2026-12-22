# DIOS

A desktop operating system in 6 MiB zipped.

> The DIOS project has been moved to the DSystemDev organization and is now called [Cronus Desktop](https://github.com/DSystemDev/cronus-desktop). This repository has been set to archived status; no further updates will be released for it.

DIOS stands for *Desktop-oriented Independent Operating System*. It is a graphical multi-tasking x86_64 OS written in [D language](https://dlang.org) with some small parts in NASM assembly, and it allows to write applications in D as well. It is tested on a real hardware and emulators like VirtualBox and QEMU.

You can use DIOS as a basis for creating your own OS! PRs implementing new features and applications are welcome.

[![Screenshot20](media/screenshot20.jpg?raw=true)](media/screenshot20.jpg?raw=true)
[![Screenshot22](media/screenshot22.jpg?raw=true)](media/screenshot22.jpg?raw=true)

## Goals

DIOS is an experimental platform for exploring system software architecture. At present, it is not a user-friendly system that an average person could install on their computer in place of Windows, and it likely never will be.

The primary objective is not so much the creation of an operating system per se, but rather an exploration of the capabilities, advantages, and specific characteristics of D within the realm of system programming, including both kernel and low-level user-space development. The project successfully demonstrates that it is entirely feasible to move away from C/C++ in this domain. That said, D is no longer unique in this regard; other projects have emerged that utilize modern languages (such as Rust, Go, and Zig) to build kernels. Consequently, the focus has shifted toward writing and debugging platform-independent system libraries in D (specifically, [RTLD](https://github.com/gecko0307/rtld) and the forthcoming [dlib2](https://github.com/gecko0307/dlib2)). DIOS serves as a perfect integration and testing platform for these projects, as any bugs in them are immediately brought to light.

## Notes

- DIOS doesn't aim to replicate either Unix or Windows. While some parts of the system are modeled after Unix and others are inspired by Windows, these design choices are primarily intended to maintain familiarity with existing systems and provide a better user experience.
- DIOS uses a monolithic kernel with all device drivers built in. It is primarily designed for modern computers and does not support legacy hardware.
- DIOS is now x86_64-only; 32-bit x86 support has been dropped.
- DIOS is an ELF kernel that requires a bootloader. Currently, only the [Limine](https://github.com/limine-bootloader/limine) bootloader is supported.
- The whole system can live on ESP. Default workflow in this repository assumes booting from a GPT-partitioned USB mass storage device on UEFI systems. CD images are no longer generated. Simply build the kernel and the userland, and copy the contents of the `bootdisk` folder to a FAT32-formatted USB drive. Select it as the first boot device in UEFI settings. It is possible to install DIOS on a SATA disk, but the process is not yet streamlined, and DIOS does not have a user-friendly graphical installer. In practice, there is currently no reason to install the system permanently due to a very limited software base, but if you still want to try, see [installation.md](https://github.com/gecko0307/dios/blob/main/doc/installation.md) for details.
- DIOS treats the CMOS time as local wall-clock time, like Windows. The kernel internally stores UTC time and a signed timezone offset from UTC in minutes defined in `/kernel/timezone.txt` file. For example, for UTC+3 this file should say `180`. A missing or invalid file defaults to `0`, meaning that the reported wall-clock time will be in UTC.
- Most userland programs are minimal reference implementations and may not meet everyone's needs. Any program can be replaced with an alternative implementation, including the graphics server.

## Features

Kernel:

- DIOS + Limine are compatible with both UEFI and BIOS (but the current build workflow supports only UEFI)
- UEFI GOP (or VESA) framebuffer
- SSE2, AVX
- IDT, GDT
- Bitmap page-frame allocator
- Low-latency HPET-based timer with legacy PIT fallback. Configurable system tick frequency (250 Hz by default)
- Minimal ACPI table reader
- I/O APIC, Local APIC
- CMOS date-time
- PCI enumeration
- Block device interface
- FAT32 (read-write) and exFAT (read-only)
- AHCI driver
- xHCI driver. USB keyboard and mouse; mass storage devices; USB hot-plug support; USB hubs support
- PS/2 keyboard and mouse
- A shell with built-in kernel commands; shell scripts
- Multi-tasking userspace; multithreading; system calls; process privilege management
- I/O channels
- Inter-process communication based on message passing
- Virtual filesystem; multiple mount points; any detected volume can be mounted as the filesystem root
- RAM filesystem image loaded from a TAR archive (`rootfs.tar`) provided by the bootloader
- SATA disk partitioning and FAT32 formatting
- Built-in VBoxVGA driver with dynamic screen resizing - no need to install VirtualBox Guest Additions
- Ethernet interface; Realtek RTL8168 and Intel e1000 drivers
- IPv4, DHCP, ICMP, UDP, TCP, DNS
- Client-server based audio stack; Intel High Definition Audio and AC'97 drivers.

Userland:

- Application runtime library (ulib), work-in-progress libc
- System Broker, a service for managing centralized public information in the system and connecting applications with each other
- Graphics server (GFXD), windowed applications, transparent windows
- Work-in-progress desktop manager with a taskbar and shortcuts
- Desktop toast notifications
- TTF font rasterization (with subpixel rendering) based on D port of [stb_truetype](https://github.com/nothings/stb/blob/master/stb_truetype.h). UTF-8 support
- Basic UI toolkit for windowed apps: button, checkbox, list view, text field
- Software 3D rendering API - port of [MiniGL](https://github.com/gecko0307/minigl)
- Experimental [GScript 3](https://github.com/gecko0307/gscript3) scripting language port
- A number of basic built-in desktop apps, including a 3D game demo
- System Audio, a sound server/mixer
- Command-line WAV/MP3/MOD player (`aplay`).

## Major Architectural Quirks

- DIOS does not support dynamic linking and probably [never will](https://harmful.cat-v.org/software/dynamic-linking/).
- DIOS is designed as a purely single-user system, so there is no distinction between a normal user and a superuser, like in Unix. Rights are granted manually, per-process, using administrator password prompt.
- There are no device files like in Unix. Block devices and partitions are managed separately from the virtual filesystem and available under symbolic names such as `sata0p2` or `usb0p1`. However, they should be mounted to the filesystem for access from applications, and the mounting process is analogous to Unix.
- `args[0]` of the process entry point is **not** the executable name! `args` contain only command line arguments. To get the process name, use `uprocName`. To get the full executable path of the process, use `uprocPath`.

## User Interface

DIOS can be used in two modes: the kernel shell mode and the graphics mode. After successful initialization, given the `gfx` agrument, the kernel immediately starts the graphics server and the desktop manager and runs the shell at the background. You can always switch to the shell with `Ctrl+F1` and back to graphics with `Ctrl+F2`. Available shell commands are listed [here](doc/commands.md).

In the graphics mode, you can open a terminal window by pressing a launcher button. Terminal's possibilities are quite limited at the moment, but you already can run built-in programs. For example:

- `about` - prints the information about the system
- `time` - prints current date and time
- `file /home/hello.txt` - prints a text file
- `image /home/lake.tga &` - displays a TGA image
- `blackboard &` - a simple sketching app
- `clock` - a digital clock
- `truetype /etc/fonts/LiberationSans-Regular.ttf &` - TTF font rasterization demo
- `aplay music.mp3` - play an MP3 file.

Full list of built-in programs is [here](doc/programs.md).

The repo also contains a number of simple examples of what can be done in DIOS userland:

- `hello` - "Hello, World!" program that prints its arguments
- `memtest` - dynamic memory allocation test
- `math` - floating-point math functions test
- `random` - random number generator test.

Applications are written in D, but they actually can be written in any language that can make platform-independent ELF64 binaries.

## Code Structure

DIOS project consists of a several structural layers, each with its own workflow.

- `src/kernel` contains the kernel code
- `src/ulib` contains the **ulib** runtime library code
- `src/user` contains the userland programs code.

## ulib

ulib stands for "user library". It is a runtime library for DIOS applications written in D. Most of it is a code ported directly from RTLD, so it provides basic building blocks to write GC-free D programs: memory allocators and a memory profiler, atomic operations, xxHash, dynamic arrays, hash maps, formatted output, type conversion, Unicode, lexical analysis, ownership system, file API, thread API, synchronization primitives, date-time API, high-precision timer, logger, RNG, fast JSON parser, DEFLATE/zlib, vector and matrix math, and even a software 3D rendering API.

RTLD module structure is kept, just replace `rtld` package with `ulib` in imports. For example, `import ulib.core.memory;` or `import ulib.container.array;`. Because Phobos/druntime are not available under DIOS, some code discipline is required to manage memory properly. Also keep in mind that ulib/RTLD API is not a drop-in Phobos replacement, so porting existing programs may be a challenge.

ulib also provides a micro-subset of libc, a bare minimum necessary for RTLD implementation. libc functions use C calling convention and can be used from non-D programs by static linking with `libulib.a`. See `ulib.libc` package.

## GFXD

[GFXD](src/user/gfxd) is a graphics server and a window manager that allows other applications to create windows and draw graphics. It is a userspace program that must be present as `/bin/gfxd.elf` in the root filesystem.

When the kernel is started with `gfx` argument (first boot option in the list), GFXD is launched automatically. If you accidently booted the system in shell mode, you can start GFXD by running `gfx start` (or `run -l1 gfxd &`) command. `Ctrl+F1` switches back to the shell, `Ctrl+F2` shows the server, `Ctrl+F3` stops it.

## "Hello, World" application in D

```d
import ulib.dios;

void main(string[] args)
{
    uprintf("Hello, World!\n");
}
```

## Building

DIOS uses its own build system written in Python that compiles the entire OS. It does the following:

- Compiles the kernel (by default `bootdisk/kernel64.bin`)
- Compiles ulib (`bootdisk/lib/libulib.a`)
- Compiles userland programs (`bootdisk/bin/*.elf`)
- Builds the root filesystem image (`bootdisk/boot/rootfs.tar`).

Prerequisites:

- Recent [LDC](https://github.com/ldc-developers/ldc)
- [NASM](http://www.nasm.us)
- Python (for running the build script).

Run `python build.py` to build everything.

Run `python build.py kernel` to build only the kernel.

Run `python build.py ulib` to build only ulib.

Run `python build.py user` to build only the userland.

Sample programs (`src/demos`) can be built individually with DUB:

```
dub build
```

All *.elf binaries of the demos are automatically copied to `bootdisk/bin`.

## Running in QEMU

Prerequisites:

- Tianocore's [Open Virtual Machine Firmware](https://wiki.osdev.org/OVMF) (`OVMF.fd`)
- [fstool](https://github.com/KarpelesLab/fstool)

Create a USB stick image from the contents of `bootdisk`:

```
python build.py usb
```

Then run

```
qemu-system-x86_64 -cpu max,+rdrand -m 512M -bios OVMF.fd -vga std ^
-device qemu-xhci,id=xhci ^
-device usb-mouse,bus=xhci.0,port=1 ^
-drive if=none,id=usbstick,file=usbstick.img,format=raw ^
-device usb-storage,bus=xhci.0,port=2,drive=usbstick,bootindex=1 ^
-drive if=none,id=hd0,file=disk.img,format=raw ^
-device ich9-ahci,id=ahci ^
-device ide-hd,drive=hd0,bus=ahci.0,bootindex=2 ^
-netdev user,id=net0 ^
-device e1000,netdev=net0 ^
-object filter-dump,id=dump0,netdev=net0,file=dios-net.pcap ^
-audiodev sdl,id=snd0,in.voices=0 ^
-device AC97,audiodev=snd0 ^
-display sdl,gl=on -rtc base=localtime -d guest_errors
```

## Running in VirtualBox

You still need fstool to make the image and QEMU to convert it to *.vdi format:

```
qemu-img convert -f raw -O vdi usbstick.img usbstick.vdi
```

Create a new virtual machine named "DIOS". Choose type "Other", version "Other/Unknown (64-bit)". It is recommended to set at least 512M of RAM.

In system settings, enable EFI. Add a USB controller and add a storage device to it. Use `usbstick.vdi` image.
