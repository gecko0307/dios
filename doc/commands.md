## Kernel Shell Commands

System information:

- `help` - show the command list
- `cpuinfo` - CPU identification and features
- `mem` - physical memory statistics
- `memmap` - show the memory map
- `hexdump [-p] ADDR [LEN]` - dump memory (-p: physical address)
- `clock` - clock source and timer status
- `irq` - interrupt controller status
- `irqstat` - interrupt counts per vector
- `pci` - enumerate PCI functions
- `history` - show recent commands
- `dmesg [N [SKIP]]` - kernel log (last N lines, SKIP lines before the end)

System control:

- `poweroff` or `shutdown` - shut down the computer
- `reboot` - restart the computer
- `crash pf|ud|div|gp` - trigger a CPU exception (kernel halts)

Network:

- `net` - list network interfaces: link, IPv4 address, DHCP lease
- `net dhcp [N]` - restart DHCP on interface N (default: all)
- `net arp [clear]` - show / clear the ARP cache
- `net stats` - packet counters and last rejection reasons (troubleshooting)
- `net dns [clear]` - show the DNS server and cache / empty the cache
- `ping [-c N] IP` - send ICMP echo requests to the given IPv4 address (default N=4)
- `nslookup HOST` - resolve a host name to an IPv4 address
- `udp listen PORT` - print UDP datagrams arriving on PORT
- `udp echo PORT` - send every datagram back to its sender
- `udp send IP PORT TEXT` - send TEXT in a datagram and show a reply, if any

Disk tools:

- `usb` - list recognized USB devices (hubs, keyboards, removable disks...)
- `disk [FILTER]` - show disks and partitions. `FILTER` is the start of a disk type (`sata` or `usb`)
- `ptable DISK gpt|mbr yes` - new empty partition table (erases the disk's partitions)
- `padd DISK SIZE|rest [esp|data]` - add a partition (SIZE in MiB). `padd DISK bios` - adds a BIOS boot partition
- `pdel PART yes` - delete partition `PART`
- `makebootable DISK [PART] yes` - install Limine BIOS boot code (`limine-bios-hdd.bin`). Not needed when creating a UEFI bootable disk
- `mkfs PART [LABEL] yes` - format partition PART as FAT32
- `sync` - flush read-write volumes to the disk

Filesystem:

- `cd [DIR]` - changes the current directory
- `mount [PART [NAME] [rw]]` - mount partition `PART` as `/mnt/NAME`, read-only unless 'rw' (FAT32 only); no args: mount all volumes found (read-only)
- `remount NAME rw|ro` - switch a mounted volume between read-write and read-only
- `umount NAME` - unmount `/NAME`
- `rmount N|NAME|id=ID [rw|ro]` - make partition N (mounted if needed), or /mnt/NAME, or the volume with the given ID the filesystem root. `rmount ramfs` reverts back to the initial RAM FS root. If called without parameters, shows the current root
- `cat PATH` - print a text file
- `append PATH TEXT` - add a line to the file
- `copytree SRC DST` - copy the contents of a directory `SRC` into `DST`

Programs:

- `programs` - list the programs in `/bin`
- `run NAME [ARGS] [&]` - run a program (`&` = run in background). Plain `NAME` works too
- `ps` - list running programs
- `kill ID` - stop a program
- `fg [ID]` - bring a background program to the foreground

Graphics server:

- `gfx [CMD]` - manage graphics server. CMD can be `status`, `start [NAME]`, `stop`, `show`, `hide`. Requires `gfxd.elf`

Shell control:

- `exec NAME [ARGS]` - execute a shell script (*.ss file). `$1..$9` hold the arguments, `$0` is the script's name
- `sleep SECONDS` - wait (Ctrl+C aborts)
- `clear` - clear the screen
