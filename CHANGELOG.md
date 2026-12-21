DIOS 0.25.0 - 22 Dec, 2026
--------------------------
- **Kernel**
  - Audio subsystem. Intel High Definition Audio and AC'97 drivers
  - New `SYS_EXT3` set for audio system calls: `SYS_AUDIO_COUNT`, `SYS_AUDIO_INFO`, `SYS_AUDIO_OPEN`, `SYS_AUDIO_CLOSE`, `SYS_AUDIO_WRITE`, `SYS_AUDIO_WRITABLE`, `SYS_AUDIO_FLUSH`, `SYS_AUDIO_DRAIN`, `SYS_AUDIO_STOP`, `SYS_AUDIO_VOLUME`, `SYS_AUDIO_SERVER_INFO`, `SYS_AUDIO_SERVER_BEGIN`, `SYS_AUDIO_SERVER_END`, `SYS_AUDIO_SERVER_MAP`, `SYS_AUDIO_SERVER_UNMAP`, `SYS_AUDIO_STREAM_CREATE`, `SYS_AUDIO_STREAM_COMMIT`, `SYS_AUDIO_STREAM_DESTROY`, `SYS_AUDIO_SEND`, `SYS_AUDIO_POLL`
- **ulib**:
  - New functions `uauDeviceCount`, `uauDeviceInfo`, `uauOpen`, `uauClose`, `uauWrite`, `uauWritable`, `uauFlush`, `uauDrain`, `uauStop`, `uauServerInfo`, `uauServerBegin`, `uauServerEnd`, `uauServerMap`, `uauServerUnmap`, `uauStreamCreate`, `uauStreamCommit`, `uauStreamDestroy`, `uauSend`, `uauPoll`
- **New programs**:
  - `simplesrv`, an HTTP server demo
  - `beep`, a simple audio signal generator
  - `aplay`, a command-line audio player.
- **GTerm**:
  - It is now possible to run a command at GTerm startup by passing argument(s).

DIOS 0.24.0 - 19 Dec, 2026
--------------------------
- **Kernel**
  - Initial TCP implementation
  - New system calls `SYS_SOC_LISTEN`, `SYS_SOC_ACCEPT`, `SYS_SOC_CONNECT`, `SYS_SOC_SHUTDOWN`, `SYS_SOC_POLL`, `SYS_SOC_INFO`
  - AC'97 driver
  - VirtualBox HGCM client
- **ulib**:
  - New system functions `ussend`, `usrecv`, `uslisten`, `usaccept`, `usconnect`, `usdisconnect`, `usshutdown`, `uspoll`, `usinfo`
  - New widget: `TileGrid`
- **Desktop**:
  - New Saturn menu with application icons and interactive search
- **New programs**:
  - `tcpsend`.

DIOS 0.23.0 - 17 Dec, 2026
--------------------------
- **Kernel**:
  - New system calls `SYS_PART_COUNT`, `SYS_BLKDEV_COUNT`, `SYS_BLKDEV_INFO`
- **ulib**:
  - Basic UI toolkit - `ulib.ui`: button, checkbox, list view, text field
  - Quoted arguments support
  - New system functions `upartCount`, `ublkDeviceCount`, `ublkDeviceInfo`
  - New module `ulib.gfx.minigl`
- **GTerm**:
  - Changing cursor position with arrow keys
- **New programs**:
  - `remount`, `root`, `unroot`, `disk`, `fsbrowser`, `minigl`.

DIOS 0.22.0 - 15 Dec, 2026
--------------------------
- **Kernel**:
  - Relative mouse mode support. New system call `SYS_GFX_SERVER_MOUSE_MODE`
  - Key release events (`GFX_MOD_RELEASE`)
  - `if/else` blocks in the shell script interpreter
- **ulib**:
  - New function `ugfxServerSetMouseMode`
  - New `Window` properties `relMouseMode`, `keyEvents`, `keyDown`
  - New functions `windowSetRelMouseMode`, `windowSetKeyEvents`, `windowKeyDown`
  - New modules `ulib.math.quaternion`, `ulib.math.matrix`, `ulib.math.transformation`, `ulib.math.decomposition`, `ulib.math.linsolve`, `ulib.math.interpolation.*` (ported from [dlib](https://github.com/gecko0307/dlib))
  - D port of [tinf](https://github.com/jibsen/tinf): new modules `ulib.data.inflate`, `ulib.data.zlib`, `ulib.data.gzip`, `ulib.data.adler32`, `ulib.data.crc32`
- **GFXD**:
  - Fix cursor lagging.

DIOS 0.21.0 - 14 Dec, 2026
--------------------------
- **Kernel**:
  - Privilege levels for processes
  - New system calls group (function numbers 400+) for raising privileges
  - New Group 0 system calls `SYS_INT`, `SYS_POWERCTL`
  - New Group 1 system calls `SYS_MOUNT_INFO`, `SYS_MOUNT`, `SYS_UMOUNT`, `SYS_REMOUNT`, `SYS_SETROOT`, `SYS_PART_FIND`
  - Administrator password management (`passwd` command)
  - Removed `mem` command, it is now a user-space program
  - Removed `cpuinfo` command, it is now a user-space program
  - Removed `shutdown` command, it is now a user-space program
  - Removed `reboot` command, it is now a user-space program
  - Removed `clock` command, because it conflicts with the `clock` program
- **ulib**:
  - New module `ulib.sys.dios.powerctl` - IPC power control request
  - New system functions `usysint`, `ushutdown`, `ureboot`, `uprivWait`, `uprivGet`, `uprivDrop`, `uprivSpawn`, `upartInfo`, `upartMount`, `upartUnmount`, `upartRemount`, `upartSetRoot`, `upartFind`
  - New module `ulib.data.base64`
  - New libc function `a64l`.
- **admin**:
  - New program `admin` to run tasks with raised privilege level
- **shutdown**:
  - New program `shutdown` that turns the computer off
- **reboot**:
  - New program `reboot` that reboots the system
- **mount**, **umount**:
  - New programs `mount` and `umount` for mounting and unmounting partitions
- **System Broker**:
  - System Broker now supports shutdown/reboot requests
- **Desktop**:
  - Ability to shutdown/reboot from the Saturn menu.

DIOS 0.20.0 - 12 Dec, 2026
--------------------------
- **Kernel**:
  - Removed `programs` command, it is now a user-space program
  - Removed `cat` command, use `file` program instead
- **ulib**:
  - New module `ulib.core.mutex`
  - New module `ulib.math.vector` (ported from [dlib](https://github.com/gecko0307/dlib))
  - New module `ulib.text.lexer` (ported from [RTLD](https://github.com/gecko0307/rtld))
  - New module `ulib.sys.dios.elf`
  - New `Canvas` methods `blitImage`, `blitImageRect`
  - New functions `parseLong`, `parseInt`, `parseIpv4`, `to` in `ulib.core.conv`
  - New functions `endsWidth`, `strip` in `ulib.text.utils`
  - New libc functions `abort`, `atexit`
  - `ulib.logger.logger`: support logging to a file
- **Desktop**:
  - Initial desktop shortcuts support. Shortcuts (links) are `*.link` files in `/home/desktop` directory. They are simple text files that specify a path of a binary to launch.

DIOS 0.19.0 - 10 Dec, 2026
--------------------------
- **Kernel**:
  - Initial DHCP, IPv4, UDP and DNS implementation
  - New system calls group (function numbers 300+) for networking and sockets
- **ulib**:
  - UDP sockets. New system functions `usocket`, `usbind`, `usclose`, `ussendto`, `usrecvfrom`
  - DNS resolving. New system functions `udnsResolve`, `udnsServer`.

DIOS 0.18.0 - 8 Dec, 2026
-------------------------
- **Kernel**:
  - Initial Ethernet support. Realtek RTL8168 and Intel e1000 drivers
  - Write combining support
  - Redesigned display manager. Support for changing display resolutions on the fly
  - VBoxVGA driver with dynamic display resizing
- **GFXD**:
  - Display resizing support
- **Desktop**:
  - Display resizing support.

DIOS 0.17.0 - 7 Dec, 2026
-------------------------
- **Kernel**:
  - New system strings: `SYS_STR_PROCNAME`, `SYS_STR_PROCPATH`
  - Inter-process communication protocol
- **ulib**:
  - New module `ulib.sys.dios.ipc` - high-level IPC API
  - New module `ulib.sys.dios.notification`
  - New system functions `uprocName`, `uprocPath`
  - New function `ugfxSurfaceCreateWithFlags`. `GFX_SURFACE_CREATE_HIDDEN` flag now creates a hidden surface
  - `windowCreate` now creates a hidden window; the first `windowCommit` or `windowCommitRect` shows it automatically
  - New functions `windowShow`, `windowHide`
  - Formatted file output in `ulib.core.io`
  - `String.toFile`
- **GFXD**:
  - Fixed the bug with windows showing up before the initial settings come into effect. Now all windows are created hidden and only shown when committed first time (or by calling `windowShow`)
- **System Broker**:
  - New built-in service. System Broker (`/bin/sysbroker.elf`, autostarted by the kernel) currently routes notification messages from applications to the desktop manager. In future it will manage processes, keep a database of installed programs and perform other important tasks
- **Desktop**:
  - Desktop toast notifications support. Notifications work via the System Broker, by sending a payload staring with `NOTIFY_MESSAGE` constant followed by title length, content length, title string and content string. `ulib.sys.dios.notification` module provides a helper function `unotify`. It can be even called from non-windowed applications, which is demonstrated in the `timer` program: it now sends a notification when time is up.

DIOS 0.16.0 - 5 Dec, 2026
-------------------------
- **Kernel**:
  - Timezone awareness. The kernel treats the CMOS time as local wall-clock time, like Windows. The system time is internally stored in UTC + a signed timezone offset from UTC in minutes read from `/kernel/timezone.txt` file at startup. For example, for UTC+3 this file should say `180`. A missing or invalid file defaults to `0`, meaning that the reported wall-clock time will be in UTC
  - `SYS_DATETIME` now accepts a second argument that indicates which time to report: 0 for UTC or non-zero for local time
  - New syscalls `SYS_FSTAT`, `SYS_THREAD_STAT`, `SYS_THREAD_CANCEL`, `SYS_THREAD_DETACH`, `SYS_TICKS_NS`
- **ulib**:
  - **Breaking change**: `DateTime` is now `UDateTime`
  - `udatetime` now accepts a second parameter that indicates which time to report: `false` for UTC or `true` for local time
  - New system functions `ufstat`, `uthreadStatus`, `uthreadIsRunning`, `uthreadCancel`, `uthreadDetach`, `uticksNs`
  - `ulib.core.file` - high-level file I/O API
  - `ulib.core.thread` - high-level object-oriented thread API
  - `ulib.time.datetime` - high-level date-time API
  - `ulib.time.timer` - nanosecond-precision timer and a stopwatch
  - `ulib.random` - non-cryptographic random number generator based on PCG + Ziggurat algorithm implementation for sampling Gaussian distribution
  - `uprintf` now support sized string argument `"%.*s"` and global floating-point output precision that can be set using `setStdoutFloatPrecision`
  - `String.fromFile`
  - Fix arguments bug in `umain.d`
- **GFXD**:
  - Rounded window corners support
- **GScript**:
  - New built-in program `gs` - a [GScript 3](https://github.com/gecko0307/gscript3) compiler and virtual machine
- **Timezone**
  - New built-in program `timezone` that reports the system timezone and allows to easily set it (run `timezone set MINUTES`). After the change, reboot is required to apply it.

DIOS 0.15.0 - 4 Dec, 2026
-------------------------
- **Kernel**:
  - Multithreading. Each process can create up to 64 threads. New syscalls `SYS_THREAD_CREATE`, `SYS_THREAD_EXIT`, `SYS_THREAD_JOIN`, `SYS_GETTID`
  - Kernel source code cleanup: all modules from `dios.core` are now organized into packages
- **ulib**:
  - **Breaking change**: `ulib.dios` is now `ulib.sys.dios`
  - New system functions `ugettid`, `uthreadCreate`, `uthreadExit`, `uthreadJoin`
  - Rich `object.d` that supports many features of D, including classes
  - Many new modules ported from [RTLD](https://github.com/gecko0307/rtld): memory allocators and profiler, xxHash, containers, formatted output, type conversion, text encodings, ownership system, JSON parser
  - New math functions: `log`, `log2`, `log10`, `ldexp`, `exp`, `exp2`, `pow`
  - New stdlib function `strtod`
  - New module `ulib.libc.errno`
  - Thread safety in `ulib.sys.dios.alloc`, `ulib.sys.dios.io`
  - UTF-8 text rendering in `ulib.gfx`, both for `textDraw` and `textCellFontDraw`. Fixed-cell text rendering moved to a separate module `ulib.gfx.textcell`
- **GFXD**:
  - Semi-transparent windows support
- **Desktop**:
  - Taskbar and main menu are now semi-transparent
- **GTerm**:
  - UTF-8 output
  - GTerm window is now semi-transparent.
- **Build System**:
  - `bootmedia` folder is now `bootdisk`.

DIOS 0.14.0 - 3 Dec, 2026
-------------------------
- **Kernel**:
  - Minor USB fixes
- **ulib**:
  - TrueType fonts support (`ulib.gfx.truetype` based on D port of stb_truetype)
- **GFXD**:
  - Inter 18pt font is now used for window titles
  - New window theme
- **Desktop**:
  - Inter 18pt font is now used for all text labels
  - Taskbar clock
  - New Saturn and GTerm icons
- **GTerm**:
  - JetBrainsMono font is now used
  - New color theme.

DIOS 0.13.0 - 2 Dec, 2026
-------------------------
- **Kernel**:
  - Wake PCI on startup
  - New syscalls `SYS_TASK_KILL`, `SYS_CH_WRITE`
- **GFXD**:
  - Many WM improvements, including task state tracking, window titles, window minimization and maximization
- **Desktop**:
  - Applications menu
  - Tasks
  - New icons + dark color theme
- **GTerm**:
  - Stdin and `Ctrl+C` support
- **Clock**:
  - New built-in application - a digital clock.

DIOS 0.12.0 - 1 Dec, 2026
-------------------------
- **Kernel**:
  - Enable AVX, if available
  - New syscall `SYS_CPUFEATURES`
  - Shell script interpreter improvements
- **ulib**:
  - New function `ucpuFeatures`
  - `ulib.math` improvements
  - Begin C standard library implementation in ulib
- **GFXD**:
  - Window resize support
- **GTerm**:
  - Resizable window
  - Scrollback
- **Blackboard**:
  - Resizable window.

DIOS 0.11.0 - 29 Nov, 2026
--------------------------
- **Kernel**:
  - Kernel disk tools (`ptable`, `padd`, `pdel`, `ramcopy`, `makebootable`, `mkfs`)
  - Kernel shell scripts support (*.ss files). A script can be executed with `exec` command
  - The kernel now automatically determines the boot media and mounts it as root
  - The kernel executes `/kernel/init.ss` at shell startup, passing arguments from the bootloader to it. This script is currently used to start the graphics server, if booted with `gfx` argument
  - Installer script (experimental). In live mode, run `exec install.ss` to install the system on the SATA disk. **Warning: not recommended for beginners!** This is currently for testing purposes; run it only on a virtual machine.
- **Build System**:
  - DIOS build workflow now supports only UEFI USB boot. All the build artifacts go to `bootmedia` folder, which contents can be directly copied to a FAT32-formatted USB stick. You can also generate an *.img image with `python build.py usb` for testing in QEMU. CD images are no longer provided.

DIOS 0.10.0 - 28 Nov, 2026
--------------------------
- **Bootloader**:
  - Upgrade to Limine 12.11.2
- **Kernel**:
  - AHCI driver. SATA disks are mounted as `/mnt/sataNpM` where `N` is the disk number, `M` is the partition number
  - Any detected volume can now be mounted as the filesystem root with `rmount` kernel command. `rmount ramfs` reverts the root back to the RAM FS
  - It is now possible to manually install DIOS on a SATA disk
- **GFXD**:
  - Window snapping
- **Desktop**:
  - Desktop now shows a splash screen on startup.

DIOS 0.9.0 - 27 Nov, 2026
-------------------------
- **Bootloader**:
  - Two different boot options: graphics mode and kernel shell
  - Add a bootloader wallpaper
- **Kernel**:
  - Non-boot HID support
  - New syscall `SYS_TASK_FIND`
- **ulib**:
  - New function `utaskfind`
  - New functions `windowSetHints`, `windowSetPosition`, `windowCreateDesktop`, `windowCreatePopup`
- **GFXD**:
  - Desktop and popup windows (`GFX_WIN_DESKTOP`, `GFX_WIN_POPUP`)
  - Updated window decoration, new close button
  - New anti-aliased cursor
- **Desktop**:
  - New built-in program `desktop.elf` - a basic desktop manager. It is automatically started by the graphics server
- **GTerm**:
  - New font (JetBrains Mono)
- **Blackboard**:
  - Bigger window, new background color.

DIOS 0.8.0 - 26 Nov, 2026
-------------------------
- **Kernel**:
  - Standard output channels and the corresponding syscalls: `SYS_CH_CREATE`, `SYS_CH_READ`, `SYS_CH_STAT`, `SYS_CH_CLOSE`
  - New syscalls `SYS_SPAWN`, `SYS_CHDIR`, `SYS_STR`, `SYS_TASK_ALIVE`, `SYS_REALPATH`
  - Unique working directory per process
  - `uptime` kernel command removed, use `time -u` instead
  - Automatically start the graphics mode after boot if `gfx` kernel argument specified
- **ulib**:
  - New functions `uspawn`, `uchdir`, `usysstr`, `utaskalive`, `urealpath`, `chCreate`, `chRead`, `chWriters`, `chClose`
- **Userspace**
  - `echo`, `about`, `pwd`, `ls`, `touch`, `mkdir`, `rmdir`, `rm`, `mv`, `cp`, `write`, `append`, `file` are now built-in programs
- **GTerm**:
  - A new built-in program `gterm.elf`, a graphical terminal.
- **Blackboard**:
  - A new built-in program `blackboard.elf`, a simple sketching application.

DIOS 0.7.0 - 26 Nov, 2026
-------------------------
- **Kernel**:
  - **ABI breaking change**: syscall numbers were changed. Now they are grouped by 100
  - Experimental FAT32 writing support. Drives are mounted as read-only by default, to enable writing run e.g. `remount usb0p1 rw`
  - File writing syscalls: `SYS_FWRITE`, `SYS_UNLINK`, `SYS_MKDIR`, `SYS_RMDIR`, `SYS_RENAME`, `SYS_SYNC`
  - New shell commands: `touch`, `mkdir`, `rmdir`, `rm`, `mv`, `cp`, `write`
  - Recovering from USB transaction errors
- **ulib**:
  - File writing functions: `ufwrite`, `uunlink`, `umkdir`, `urmdir`, `urename`, `usync`
  - TGA loader (`ulib.gfx.tga`)
  - Improved `uprintf`: leading zeros, `%k`, `%X`.
- **Build System**:
  - Improved `build.py`. It now compiles ulib and the userspace: a single `python build.py` builds the entire system at once. Build parameters are taken from `build.toml` config.

DIOS 0.6.0 - 25 Nov, 2026
-------------------------
- **Kernel**:
  - `/` is now a read-only virtual root FS loaded from an archive (`rootfs.tar`) provided by the bootloader. `rootfs.tar` is generated by the `build.py` script after kernel compilation from the contents of the `rootfs` directory
  - Multi-mounting. Disk volumes are now mounted as virtual directories under `/mnt` (e.g. `/mnt/usb0p1`)
  - Sector cache for block devices that speeds up USB reads
  - The kernel looks for programs in `/bin`
  - `gfxd.elf` is not a boot module anymore, it is now stored in the rootfs as `/bin/gfxd.elf`
- **GFXD**
  - Window decorations and dragging
  - Cursor is now loaded from `/etc/gfxd/cursor.tga`
  - Many performance improvements.

DIOS 0.5.0 - 24 Nov, 2026
-------------------------
- **Kernel**:
  - User-space graphics server support. Kernel now can give ownership of the screen to a userspace service. `Ctrl+F1` switches back to the shell, `Ctrl+F2` shows the server, `Ctrl+F3` stops it
  - New system calls `SYS_DATETIME`, `SYS_RANDOM`
  - Syscall extension hooks
- **ulib**:
  - `ulib.gfx`, a graphics API. `ulib.gfx.proto` provides a kernel graphics protocol; `ulib.gfx.canvas` implements a simple 2D canvas; `ulib.gfx.window` implements a window abstraction
  - New functions `urandom`, `memcmp`,  `alignUp`, `alignDown`, `uputi`, `uprintf`, `udatetime`
  - Buffered standard output
- **GFXD**
  - A userspace graphics server. Not much is implemented in it at the moment, but it already allows applications to render something on the screen.

DIOS 0.4.0 - 23 Nov, 2026
-------------------------
- **Kernel**:
  - Multi-tasking support
  - New shell commands `ps`, `kill`, `fg`
  - Ability to run programs in background with `&` postfix
- **ulib**:
  - Runtime entry point that allocates an arguments array and calls compiler-generated `_Dmain`
  - `ulib.math` - elementary math functions
  - `ulib.core.traits`.

DIOS 0.3.1 - 22 Nov, 2026
-------------------------
- USB hot-plug support
- USB hubs support.

DIOS 0.3.0 - 22 Nov, 2026
-------------------------
- Kernel heap allocator
- Userspace heap alloactor
- A single-mount read-only filesystem
- USB mass storage devices; FAT32 and exFAT support
- Running programs from a USB stick
- FS syscalls
- New date-time module; `time` shell command
- Kernel log; `dmesg` shell command
- New workflow for building sample applications.

DIOS 0.2.0 - 21 Nov, 2026
-------------------------
- Basic ELF64 userspace programs support. They are currently loaded by Limine as kernel modules (the kernel itself doesn't have a file system)
- CMOS date-time reading
- More kernel shell commands
- Switch to Python for building.

DIOS 0.1.0 - 21 Nov, 2026
-------------------------
- IDT
- GDT
- HPET timer that replaces the legacy PIT
- I/O APIC, Local APIC
- USB keyboard support; interrupt-driven PS/2 keyboard; Shift support
- A simple shell for running built-in kernel commands.

DIOS 0.0.4 - 20 Nov, 2026
-------------------------
- The kernel was ported to x86_64, support for x86 was dropped
- The bootloader is now Limine, which provides UEFI support
- Initial USB 3.0 support
- Many fixes and improvements across the codebase.

Early development (c. 2017 - 2020)
----------------------------------
- GRUB/Multiboot
- VGA text mode
- Basic console output.
