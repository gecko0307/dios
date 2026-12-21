# DIOS Programs

These programs are available in `/bin` directory and are recognized as commands by the kernel shell and the user-space terminal.

System information:

- `about` - prints information about the operating system
- `cpuinfo` - CPU identification and features
- `mem` - physical memory statistics

Process management:

- `admin LEVEL PROGRAM [ARGS]` - executes a program with a raised privilege level. `LEVEL` can be `-1` or `-2` (see [privilege_levels.md](privilege_levels.md) for details). Useful to execute programs that don't raise their level themselves; otherwise it is not necessary
- `programs` - list the programs in `/bin`

Files:

- `pwd` - prints the current directory
- `ls [PATH]` - lists a directory
- `touch PATH` - create a file
- `mkdir PATH` - create a directory
- `rmdir PATH` - remove a directory
- `rm PATH` - remove a file
- `mv SRC DEST` - rename or move within a volume (DEST may be a directory)
- `cp SRC DEST` - copy (DEST may be a directory)
- `write PATH TEXT` - replace file's content by TEXT
- `append PATH TEXT` - add a line to the file
- `file PATH [OFFSET]` - prints a text file, optionally starting at a byte offset
- `disk [FILTER]` - show disks and partitions. `FILTER` is the start of a disk type (`sata` or `usb`)
- `mount PARTITION NAME [r|rw]` - mounts a partition to the filesystem under a mount point `/mnt/NAME`. **Requires privilege level 2**
- `umount PARTITION|NAME` - unmounts a partition (or a mount point name). **Requires privilege level 2**
- `remount NAME r|rw` - remounts a partition (or a mount point) with new access flags. **Requires privilege level 2**
- `root PARTITION|NAME` - makes a mounted partition/mount point the filesystem root. **Requires privilege level 2**
- `unroot` - resets the filesystem root to default which is currently always the RAM FS. **Requires privilege level 2**

Time:

- `time [-u]` - prints current date and time. `-u` prints time since the system boot
- `timer Ns|Nm|Nh` - sets a timer. N - durarion in seconds, minutes, or hours
- `timezone` - prints the configured UTC offset; `timezone set MINUTES` writes `/kernel/timezone.txt`: signed minutes east of UTC, range -720 to 840; requires a writable FAT32 root and a reboot to apply

Services:

- `gfxd` - graphics server
- `sysbroker` - system broker
- `desktop` - desktop manager

Desktop applications:

- `gterm` - graphical terminal
- `fsbrowser` - a simple directory browser
- `image [PATH]` - displays an image (only TGA format is supported currently)
- `blackboard` - a tiny sketching application
- `clock` - a desktop digital clock
- `truetype PATH` - TrueType font demonstration
- `minigl` - [MiniGL](https://github.com/gecko0307/minigl) software rasterization demo

Networking:

- `udpsend HOST PORT MESSAGE` - sends a plain text message to a given address via UDP
- `tcpsend HOST PORT MESSAGE` - sends a plain text message to a given address via TCP

Audio:

- `aplay [-v PERCENT] FILE` - command-line audio player. Currently supported formats are PCM/WAV, MPEG-1 Layer I, II and III (MP1/MP2/MP3), MOD
- `beep [FREQ [DURATION]]` - plays a sinewave. FREQ is a frequency in Hz, DURATION is in milliseconds

Scripting:

- `gs PATH [-- ARGS]` - executes a script in GScript 3 language

Miscellaneous:

- `echo TEXT` - prints TEXT
- `parable` - an easter egg: prints a random short story from Alexander Golubev's "Parables of Computer Dwellers". `parable ru` prints Russian versions of the parables.
