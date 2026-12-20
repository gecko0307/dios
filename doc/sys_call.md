# System Call

The system call is a DIOS kernel function call that can be made from applications. System calls are made with a single entry, `sys_call`, for all the functions.

Despite being a young, pre-alpha-stage operating system, DIOS already has a stable kernel ABI.

## Specification

`long sys_call(ulong nr, ulong a0, ulong a1, ulong a2)`

Calls a kernel function. `nr` is a function number, `a0`, `a1`, `a2` are parameters.

Kernel functions are organized to groups. There are 10 standard groups with 100 reserved function numbers in each. This allows to extend each group without breaking the ABI in the future.

- `SYS_GROUP0` - functions 0-99
- `SYS_GROUP1` - functions 100-199
- `SYS_GROUP2` - functions 200-299
- `SYS_GROUP3` - functions 300-399
- `SYS_GROUP4` - functions 400-499
- `SYS_GROUP5` - functions 500-599
- `SYS_GROUP6` - functions 600-699
- `SYS_GROUP7` - functions 700-799
- `SYS_GROUP8` - functions 800-899
- `SYS_GROUP9` - functions 900-999

In addition to the first 999 reserved functions, 4 extended sets are supported. Their meaning is configuration-defined because the kernel can bind different syscall handler hooks to each set.

Each extended set reserves 1000 functions:

- `SYS_EXT1` - functions 1000-1999. Hardwired to the graphics protocol ABI
- `SYS_EXT2` - functions 2000-2999. Hardwired to the IPC protocol ABI
- `SYS_EXT3` - functions 3000-3999. Hardwired to the audio protocol ABI
- `SYS_EXT4` - functions 4000-4999

## Functions List

Group 0 - process control, memory control, system info:

- `SYS_EXIT` (0) - terminates the application. Return code is passed via `a0`
- `SYS_WRITE` (1) - writes to the standard output (the kernel shell, if running in text mode, or the current output channel if running in a userspace terminal). `a0` is the start pointer, `a1` is the number of characters to write
- `SYS_GETKEY` (2) - returns currently pressed ASCII key code. If `a0` is 0, immediately returns -1 if no key is pressed, otherwise waits until a key is pressed
- `SYS_SLEEP` (3) - stops execution for a given time in milliseconds (`a0`)
- `SYS_TICKS` (4) - returns the number of millisecond ticks since the system start
- `SYS_CLEAR` (5) - clears the standard ouput (the kernel shell, if running in text mode)
- `SYS_BRK` (6) - changes the program break. If `a0` is 0, returns the current break; otherwise sets the break to requested, returns the new break or -1 on error
- `SYS_YIELD` (7) - let other runnable threads or programs run now
- `SYS_GETPID` (8) - returns the process ID
- `SYS_DATETIME` (9) - retrieves current date and time. `a0` is a pointer to an output `DateTime` struct; `a1` is 0 for UTC or non-zero for local time. Returns 0. The local UTC offset is a signed number of minutes east of UTC in `/kernel/timezone.txt` (for example, `180` means UTC+03:00); a missing or invalid file defaults to 0
- `SYS_RANDOM` (10) - generates a random number. This function currently directly uses a hardware RNG (RDRAND)
- `SYS_SPAWN` (11) - executes a userspace program (ELF64 binary). `a0` is the path to an executable, `a1` is a zero-terminated arguments string, `a2` - stdout descriptor (where `SYS_WRITE` output goes): `STDOUT_CONSOLE`, `STDOUT_INHERIT`, or a channel from `SYS_TTY_CREATE`
- `SYS_STR` (12) - retrieves a system information string to a user-provided buffer (**without** a null-terminator). `a0` - output buffer, `a1` - buffer size in bytes, `a2` - string identifier `SYS_STR_*`. If `a0` is null, or `a1` is 0, nothing is written and the full length of a system string in bytes is returned. Otherwise returns number of bytes actually written, or -1 on error
- `SYS_TASK_ALIVE` (13) - returns 1 if a task is running, 0 otherwise. `a0` is a task ID
- `SYS_TASK_FIND` (14) - returns the ID of the oldest running task whose name is the given string. `a0` is the name (without the directory and `.elf` extension). Returns 0 if there is none, -1 on error
- `SYS_CPUFEATURES` (15) - returns bit flags indicating CPU extensions, such as SSE2, AVX, FMA3 and others
- `SYS_TASK_KILL` (16) - ends a program that was started with a channel the current process reads. The program is gone when `SYS_TASK_ALIVE` says so
- `SYS_THREAD_CREATE` (17) - creates a joinable thread in the current process. `a0` is its user entry point (`void function(void*)`), `a1` is the entry argument, and `a2` is a user-mode return stub called if the entry point returns. Returns a thread ID or -1
- `SYS_THREAD_EXIT` (18) - ends the calling thread with exit code `a0`; other process threads continue
- `SYS_THREAD_JOIN` (19) - waits for thread ID `a0` in the same process. `a1` is an optional writable `long*` for the exit code. Returns 0 or -1. A thread may be joined once
- `SYS_GETTID` (20) - returns the ID of the calling thread
- `SYS_THREAD_STAT` (21) - returns thread status (`TS_INVALID` on invalid thread ID). `a0` is the thread ID. If the status is `TS_ZOMBIE`, stores thread's exit code by `a1` address (if it is non-null).
- `SYS_THREAD_CANCEL` (22) - immediately stops a thread in the calling process. `a0` is the thread ID. Returns 0 on success or -1 on error; a later join reports exit code -1
- `SYS_THREAD_DETACH` (23) - makes a thread in the calling process unjoinable and automatically reclaims its resources after exit. `a0` is the thread ID. Returns 0 on success or -1 if invalid, already joined, or currently being joined
- `SYS_TICKS_NS` (24) - 
- `SYS_GETSCANCODE` (25) - 
- `SYS_INT` (26) - 
- `SYS_POWERCTL` (27) - 

Group 1 - filesystem control:

- `SYS_OPEN` (100) - opens a file/directory. `a0` is a zero-terminated path. Returns a descriptor on success, or -1 on error
- `SYS_READ` (101) - reads bytes from the file at the current offset. `a0` is the file descriptor, `a1` is the destination buffer, `a2` is the number of bytes to read. Returns number of bytes actually read (0 = end of file), or -1 on error. Currently `SYS_READ` is limited to 2 MiB per one call
- `SYS_FWRITE` (102) - writes bytes to the given file (if opened for writing). `a0` is the file descriptor, `a1` is the input buffer, `a2` is the size of the input in bytes. Returns the number of bytes written (fewer than the input if the volume is full), or -1 on error
- `SYS_CLOSE` (103) - closes the file. `a0` is the file descriptor. Returns 0 on success, -1 on error
- `SYS_SEEK` (104) - jumps to a byte offset in the file. `a0` is the file descriptor, `a1` is the offset, `a2` is the origin for the new offset (`SEEK_SET = 0`, `SEEK_CUR = 1`, `SEEK_END = 2`). Returns a new position, or -1 on error
- `SYS_STAT` (105) - retrieves file stats by path. `a0` is a zero-terminated path, `a1` is the pointer to an output `UStat` structure. Returns 0 on success, -1 if the path does not exist
- `SYS_READDIR` (106) - retrieves the next entry of an opened directory. `a0` is the directory descriptor, `a1` is the pointer to an output `UDirent` structure. Returns 1 if filled in, 0 if there are no more entries, -1 on error
- `SYS_GETCWD` (107) - writes current working directory into a provided buffer. `a0` is the pointer to an output buffer, `a1` is the buffer size in bytes. Returns CWD length or -1 on error
- `SYS_UNLINK` (108) - deletes a file. `a0` is a zero-terminated path. Returns 0 on success or a negative error code (`UERR_*`)
- `SYS_MKDIR` (109) - creates a directory. `a0` is a zero-terminated path. Returns 0 on success or a negative error code (`UERR_*`)
- `SYS_RMDIR` (110) - removes an empty directory.`a0` is a zero-terminated path. Returns 0 on success or a negative error code (`UERR_*`)
- `SYS_RENAME` (111) - renames or moves a file or directory within one volume; the new name must not exist. `a0` is a zero-terminated path. Returns 0 on success or a negative error code (`UERR_*`)
- `SYS_SYNC` (112) - asks the disks to put everything they hold on the medium
- `SYS_CHDIR` (113) - changes the current directory. Returns 0 on success or a negative error code: `UERR_NOT_FOUND` or `UERR_NOT_DIR`
- `SYS_REALPATH` (114) - creates the absolute, normalized form of a given path. `a0` is a null-terminated input path, `a1` is a pointer to an output buffer, `a2` is the buffer size in bytes. Returns the resulting path's length, -1 if it does not fit or a pointer is invalid
- `SYS_FSTAT` (115) - retrieves file stats by descriptor. `a0` is the file descriptor, `a1` is the pointer to an output `UStat` structure. Returns 0 on success, -1 if the descriptor is invalid
- `SYS_PART_INFO` (116) - 
- `SYS_MOUNT_INFO` (117) - 
- `SYS_MOUNT` (118) - 
- `SYS_UMOUNT` (119) - 
- `SYS_REMOUNT` (120) - 
- `SYS_SETROOT` (121) - 
- `SYS_PART_FIND` (122) - 
- `SYS_PART_COUNT` (123) -
- `SYS_BLKDEV_COUNT` (124) -
- `SYS_BLKDEV_INFO` (125) -

Group 2 - channel control:

- `SYS_CH_CREATE` (200) - creates a standard output channel. Returns its descriptor (> 0), or -1 if there is no room for another one
- `SYS_CH_READ` (201) - reads from a channel. Does not wait. `a0` is the channel descriptor, `a1` is the pointer to an output buffer, `a2` is the buffer size in bytes. Returns the number of bytes read (0 = nothing in the channel right now), or -1 if the channel doesn't belong the program or is gone
- `SYS_CH_STAT` (202) - returns the number of programs that are writing to a channel now (they end by themselves). `a0` is the channel descriptor. Returns -1 on error
- `SYS_CH_CLOSE` (203) - closes a channel. Programs still writing to it lose their output (their `SYS_WRITE` calls fail). It is also closed at exit. `a0` is the channel descriptor
- `SYS_CH_WRITE` (204) - sends keys to the programs that write to a channel

Group 3 - sockets and network control:

- `SYS_ETH_NDEV` (300) - returns the number of Ethernet controllers
- `SYS_ETH_DEVINFO` (301) - fills the `UEthDeviceInfo` structure pointed by `a1` for the Ethernet device at index `a0`. Returns `SOC_OK` (0) on success, or `SOC_EINVAL` (-8) if a parameter is invalid
- `SYS_SOC_OPEN` (320) - opens a socket. `a0` is the protocol: `SOC_PROTOCOL_UDP` (0) or `SOC_PROTOCOL_TCP` (1). Returns the socket descriptor, or a negative `SOC_E*` code on error
- `SYS_SOC_BIND` (321) - binds the socket `a0` to a port `a1` (0 = any free one)
- `SYS_SOC_CLOSE` (322) - closes the socket `a0`, A TCP connection finishes its closing handshake in the background
- `SYS_SOC_SENDTO` (323) - UDP: sends one datagram to a `UInternetAddess` pointed by `a1`, or to the default peer if `a1` is null (needs `SYS_SOC_CONNECT`); returns the bytes sent. TCP: `a1` is ignored; queues up to `SOC_MAX_IO` bytes and returns how many were taken (possibly fewer than asked), or `SOC_EAGAIN` if the send buffer is full. `a2` points to a `UPacketData` structure
- `SYS_SOC_RECVFROM` (324) - UDP: receives one datagram (cut to the buffer's capacity; a connected socket only gets its peer's) and returns its length. TCP: returns the bytes that have arrived (up to `SOC_MAX_IO`), 0 at end of stream. `SOC_EAGAIN` if there is nothing yet. `a1` points to an output `UPacketBuffer`. `a2` (optional, may be null) receives the sender's `UInternetAddress`
- `SYS_SOC_LISTEN` (325) - TCP: turns a bound socket `a0` into a listener with room for `a1` waiting connections
- `SYS_SOC_ACCEPT` (326) - TCP: takes the oldest finished connection from the listener socket `a0`. Returns the new socket's descriptor, or `SOC_EAGAIN` if none is waiting (use `SYS_SOC_POLL` with `SOC_POLLIN`). `UInternetAddress` pointed by `a1` (optional, may be null) is the peer's address.
- `SYS_SOC_CONNECT` (327) - TCP: starts the handshake for the socket `a0` with the `UInternetAddress` pointed by `a1`. Returns `SOC_EINPROGRESS`; wait for `SOC_POLLOUT` with `SYS_SOC_POLL`, then `SYS_SOC_INFO` says whether it worked (state `SOC_ST_CONNECTED`) or why not (`error` field). UDP: sets the default peer, so that `SYS_SOC_SENDTO`/`SYS_SOC_RECVFROM` work without an address and only this peer's datagrams are received; `a1` = 0 removes it
- `SYS_SOC_SHUTDOWN` (328) - TCP: `a1` = `SOC_SHUT_WR` (1) sends end of stream after the queued data
- `SYS_SOC_POLL` (329) - waits until one of `a1` (1..`SOC_MAX_POLL`) sockets listed in the `UPollEntry` array (pointed by `a0`) is ready for what its `events` ask (`SOC_POLLIN`: something to receive, or a connection to accept, or end of stream; `SOC_POLLOUT`: send would not wait, or connect has finished), or an error or hang-up happened (always reported). `revents` of each entry is filled in. `a2` is a timeout in milliseconds: 0 = just look, all ones (-1) = wait as long as it takes. Returns the number of ready entries (0 on timeout). An entry that is not an open socket has `SOC_POLLNVAL` in `revents`
- `SYS_SOC_INFO` (330) - fills a `USocketInfo` structure pointed by `a1` for the socket `a0`. For TCP it also returns and clears the pending error (a failed connect, a reset)
- `SYS_DNS_RESOLVE` (340) - resolves a host name to an IPv4 address. `a0` is the pointer to a name; `a1` is the name length (1-254 byte(s)); `a2` is the pointer to `DnsResult` structure. Blocks the calling thread until there is an answer, up to about 6 seconds. Returns 0 on success, or a negative `DNS_E*` code on error
- `SYS_DNS_SERVER` (341) - stores the IPv4 address of the DNS server (4 bytes) by the pointer `a0`. Returns 0 on success, or `DNS_ENOSERVER` if no server is configured

Group 4 - administrative tasks and privilege level control:

- `SYS_UPRIV_WAIT` (400) - 
- `SYS_UPRIV_GET` (401) - 
- `SYS_UPRIV_DROP` (402) - 
- `SYS_UPRIV_SPAWN` (403) - 

Extended Set 1 - the graphics protocol:

- `SYS_GFX_INFO` (`SYS_EXT1 + 0`) - retrieves the graphics information. `a0` is a pointer to `GfxInfo` structure. Returns 0 on success
- `SYS_GFX_SERVER_BEGIN` (`SYS_EXT1 + 1`) - process becomes the graphics server and takes ownsership of the screen. Fails (returning -1) if a graphics server is already running. Surfaces of programs that are already running are announced as `GFX_EV_SURFACE_NEW`
- `SYS_GFX_SERVER_END` (`SYS_EXT1 + 2`) - gives up the server role, the kernel shell gets the screen back. Also happens when the process terminates
- `SYS_GFX_SERVER_PRESENT` (`SYS_EXT1 + 3`) - copies a region of the back buffer to the screen. `a0` is a pointer to a screen-sized buffer of 0x00RRGGBB pixels. `a1` is a pointer to `GfxRect` structure that defines a copy region. `a2` is the buffer pitch in bytes, or 0 for a tightly packed rows (pitch = width * 4). Returns 1 if the buffer was copied, 0 if the shell owns the screen (nothing happens), or -1 on error
- `SYS_GFX_SERVER_MAP` (`SYS_EXT1 + 4`) - maps the surface into the current process. `a0` is a pointer to `GfxSurfaceDesc` structure. On success `width`, `height`, `stride`, `pixels` and `owner` are set. Mapping twice gives the same address
- `SYS_GFX_SERVER_UNMAP` (`SYS_EXT1 + 5`) - unmaps the surface. `a0` is a surface ID. Do this after `GFX_EV_SURFACE_GONE` event, once nothing uses its pixels anymore; the memory is only freed then
- `SYS_GFX_SURFACE_CREATE` (`SYS_EXT1 + 6`) - creates a drawable area. `a0` is a pointer to `GfxSurfaceDesc` structure. Fill in `width` and `height` fields. On success, `id`, `stride` and `pixels` fields are set and 0 is returned. The surface starts out black
- `SYS_GFX_SURFACE_COMMIT` (`SYS_EXT1 + 7`) - tells the server that a region of the surface is changed. `a0` is the ID of a surface. `a1` is a pointer to `GfxRect` structure that defines a modified region (if `null`, entire surface is modified)
- `SYS_GFX_SURFACE_DESTROY` (`SYS_EXT1 + 8`) - gives the surface back to the server. Its pixels are no longer yours. `a0` is the ID of a surface
- `SYS_GFX_SEND` (`SYS_EXT1 + 9`) - sends an event. `a0` is the ID of a surface. `a1` is a pointer to an outgoing `GfxEvent` structure. When sent from a client to the server, `type` must be >= `GFX_EV_USER`; `surface` is one of yours or 0. Returns 0 on success
- `SYS_GFX_POLL` (`SYS_EXT1 + 10`) - polls for the next event for this process. `a0` is a pointer to an incoming `GfxEvent` structure. `a1` is wait time in milliseconds (0 = don't wait, negative value = wait for as long as it takes). Returns 1 if the event was receoved, 0 on timeout, -1 on error.

Extended Set 2 - the IPC protocol:

- `SYS_IPC_ENDPOINT_CREATE` (`SYS_EXT2 + 0`) - 
- `SYS_IPC_ENDPOINT_CLOSE` (`SYS_EXT2 + 1`) - 
- `SYS_IPC_ENDPOINT_GRANT` (`SYS_EXT2 + 2`) - 
- `SYS_IPC_SEND` (`SYS_EXT2 + 3`) - 
- `SYS_IPC_TRY_RECEIVE` (`SYS_EXT2 + 4`) - 
- `SYS_IPC_WAIT` (`SYS_EXT2 + 5`) - 
- `SYS_IPC_BROKER_BEGIN` (`SYS_EXT2 + 6`) - 

Extended Set 3 - the audio protocol:

- `SYS_AUDIO_COUNT` (`SYS_EXT3 + 0`) - returns the number of audio devices
- `SYS_AUDIO_INFO` (`SYS_EXT3 + 1`) - retrieves information about a devive (`a0`); fills `UAudioInfo` structure pointed by `a1`. Returns 0 on success, or `AUDIO_E*` on error
- `SYS_AUDIO_OPEN` (`SYS_EXT3 + 2`) - opens an audio client for a device (`a0`). The format (pointer to `UAudioFormat` structure in `a1`) may be null. There may be only one client per device; it is released when the process exits. Returns 0 on success, or `AUDIO_E*` on error
- `SYS_AUDIO_CLOSE` (`SYS_EXT3 + 3`) - 
- `SYS_AUDIO_WRITE` (`SYS_EXT3 + 4`) - 
- `SYS_AUDIO_WRITABLE` (`SYS_EXT3 + 5`) - 
- `SYS_AUDIO_FLUSH` (`SYS_EXT3 + 6`) - 
- `SYS_AUDIO_DRAIN` (`SYS_EXT3 + 7`) - 
- `SYS_AUDIO_STOP` (`SYS_EXT3 + 8`) - 
- `SYS_AUDIO_VOLUME` (`SYS_EXT3 + 9`) - 
- `SYS_AUDIO_SERVER_INFO` (`SYS_EXT3 + 16`) - 
- `SYS_AUDIO_SERVER_BEGIN` (`SYS_EXT3 + 17`) - 
- `SYS_AUDIO_SERVER_END` (`SYS_EXT3 + 18`) - 
- `SYS_AUDIO_SERVER_MAP` (`SYS_EXT3 + 19`) - 
- `SYS_AUDIO_SERVER_UNMAP` (`SYS_EXT3 + 20`) - 
- `SYS_AUDIO_STREAM_CREATE` (`SYS_EXT3 + 21`) - 
- `SYS_AUDIO_STREAM_COMMIT` (`SYS_EXT3 + 22`) - 
- `SYS_AUDIO_STREAM_DESTROY` (`SYS_EXT3 + 23`) - 
- `SYS_AUDIO_SEND` (`SYS_EXT3 + 24`) - 
- `SYS_AUDIO_POLL` (`SYS_EXT3 + 25`) - 

## Bit Masks and Constants

What `SYS_CPUFEATURES` call returns:

```d
enum: uint
{
    SIMD_SSE2  = 1u << 0,
    SIMD_AVX   = 1u << 1,
    SIMD_FMA3  = 1u << 2,
    SIMD_SSE3  = 1u << 3,
    SIMD_SSSE3 = 1u << 4,
    SIMD_SSE41 = 1u << 5,
    SIMD_SSE42 = 1u << 6,
    SIMD_AVX2  = 1u << 7,
    SIMD_F16C  = 1u << 8,
    CPU_POPCNT = 1u << 9,
    CPU_BMI1   = 1u << 10,
    CPU_BMI2   = 1u << 11,
    CPU_LZCNT  = 1u << 12
}
```

Recognized by `SYS_STR`:

```d
enum: uint
{
    SYS_STR_VERSION  = 0,
    SYS_STR_ABOUT    = 1,
    SYS_STR_PROCNAME = 2,
    SYS_STR_PROCPATH = 3
}
```

Predefined stdout targets for `SYS_SPAWN`:

```
enum: uint
{
    STDOUT_CONSOLE = 0,           // the kernel console (what the kernel shell shows)
    STDOUT_INHERIT = 0xFFFFFFFF   // wherever the spawning program writes itself
}
```

`SYS_OPEN` flags:

```d
enum: int
{
    O_RDONLY = 0,
    O_WRONLY = 1,
    O_RDWR   = 2,
    O_CREATE = 0x40,   // create the file if it does not exist
    O_TRUNC  = 0x200,  // make it empty
    O_APPEND = 0x400   // every write goes to the end
}
```

Error codes returned by the file system calls that change things:

```d
enum: int
{
    UERR_IO = -1,
    UERR_NOT_FOUND = -2,
    UERR_EXISTS = -3,
    UERR_NO_SPACE = -4,
    UERR_BAD_NAME = -5,
    UERR_NOT_EMPTY = -6,
    UERR_IS_DIR = -7,
    UERR_NOT_DIR = -8,
    UERR_READ_ONLY = -9,
    UERR_INVALID = -10
}
```

`SYS_SEEK` origins:

```d
enum: int
{
    SEEK_SET = 0,
    SEEK_CUR = 1,
    SEEK_END = 2
}
```

Key codes returned by `SYS_GETKEY` (besides plain ASCII; Enter is 10):

```d
enum: int
{
    KEY_UP = 0x101,
    KEY_DOWN = 0x102,
    KEY_LEFT = 0x103,
    KEY_RIGHT = 0x104,
    KEY_HOME = 0x105,
    KEY_END = 0x106,
    KEY_DELETE = 0x107
}
```

Thread status:

```d
enum: int
{
    TS_INVALID  = -1,
    TS_READY     = 1,
    TS_SLEEP     = 2,
    TS_WAIT_KEY  = 3,
    TS_WAIT_JOIN = 4,
    TS_ZOMBIE    = 5,
    TS_WAIT_IPC  = 6
}
```

Ethernet constants:

```d
enum uint ETH_MAX_DEVICES = 8;
enum uint ETH_MAX_DEVICE_NAME_LEN = 64;
enum uint ETH_HDR = 14;
enum uint ETH_CRC = 4;
enum uint ETH_MIN_FRAME = 60;   // without CRC
enum uint ETH_MAX_FRAME = 1514; // without CRC
```

IPv4 constants:

```d
enum uint IPV4_MIN_HDR = 20;
enum uint IPV4_PROTO_ICMP = 1;
enum uint IPV4_PROTO_UDP = 17;
enum uint IPV4_MAX_PAYLOAD = ETH_MAX_FRAME - ETH_HDR - IPV4_MIN_HDR;
enum uint UDP_HDR = 8;
enum uint IPV4_MAX_UDP_PAYLOAD = IPV4_MAX_PAYLOAD - UDP_HDR;
enum uint UDP_MAX_DGRAM = IPV4_MAX_UDP_PAYLOAD;
```

Socket API constants:

```
enum uint SOC_PROTOCOL_UDP = 0;
enum uint SOC_MAX_PORT = 65535;
enum uint SOC_UDP_MAX_SOCKETS_PER_PROCESS = 8;
```

UDP socket error codes:

```d
enum: int
{
    UDP_OK = 0,
    UDP_EBADF = -1,      // not an open socket
    UDP_EMSGSIZE = -2,   // datagram too long
    UDP_ENOROUTE = -3,   // no configured interface / gateway
    UDP_EARP = -4,       // next hop not resolved yet: ARP request sent, retry
    UDP_EAGAIN = -5,     // nothing received
    UDP_EADDRINUSE = -6, // port already bound (or reserved)
    UDP_ENOSOCKETS = -7, // table full
    UDP_EINVAL = -8,     // invalid syscall argument
    UDP_EIO = -9         // the NIC refused the frame
}
```

## Data Types

Used in `SYS_DATETIME`:

```d
struct UDateTime
{
    ushort year;
    ubyte month;
    ubyte day;
    ubyte weekday;
    ubyte hour;
    ubyte minute;
    ubyte second;
}
```

Used in `SYS_STAT`:

```d
struct UStat
{
    ulong size;
    uint mtime; // DOS timestamp: (year-1980)<<25 | month<<21 | day<<16 | hour<<11 | min<<5 | sec/2
    uint isDir;
}
```

Used in `SYS_READDIR`:

```d
struct UDirent
{
    ulong size;
    uint mtime;
    uint isDir;
    char[256] name;
}
```

Thread entry point:

```d
alias UThreadFunction = extern(C) void function(void*);
```

IPv4 address:

```
alias UIPv4Addr = ubyte[4];
```

IPv4 configuration:

```d
struct UIPv4Config
{
    UIPv4Addr address;
    UIPv4Addr netmask;
    UIPv4Addr gateway;
    UIPv4Addr dns; // primary DNS server (0.0.0.0 if unknown)
}
```

Internet address, used in `SYS_SOC_SENDTO`, `SYS_SOC_RECVFROM`:

```d
struct UInternetAddress
{
    UIPv4Addr ipv4;
    ushort port;
}
```

Used in `SYS_SOC_SENDTO`:

```d
struct UPacketData
{
    const(ubyte)* ptr;
    size_t length;
}
```

Used in `SYS_SOC_RECVFROM`:

```d
struct UPacketBuffer
{
    ubyte* ptr;
    size_t capacity;
}
```

Used in `SYS_DNS_RESOLVE`:

```d
struct UDnsResult
{
    UIPv4Addr ipv4;
    uint ttl;
}
```
