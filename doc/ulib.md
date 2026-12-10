# ulib Runtime Library

ulib is a runtime library for DIOS applications written in D. Most of its core functions are libc-like and self-explanatory; they are prefixed with "u" to avoid conflicts with libc, because they are not 100% compatible.

On top of u-functions a partial [RTLD](https://github.com/gecko0307/rtld) port is implemented. RTLD is an alternative runtime for D, a partial replacement for Phobos/druntime. The port doesn't support OpenGL because there is no OpenGL implementation for DIOS.

## Feature List

- System calls organized into groups. Group 0 covers process, thread, and memory management; Group 1 handles file system requests; Group 2 manages channels which allow an application to read the standard output of other applications; Group 3 manages networking. There is also support for 4 extended sets of system calls, with the first extension reserved for the kernel's graphical protocol.
- Atomic operations.
- A thread-safe dynamic memory allocator.
- A minimal D runtime (`object.d`) that allows to write applications in full-featured D rather than a stripped-down `betterC` subset. It includes support for classes, dynamic casting, `TypeInfo`, and more. The code for `object.d` is taken almost verbatim from RTLD project. The runtime implements a low-level stub that prepares the environment for the standard D entry point, allowing applications to use the familiar `void main(string[] args)` function.
- Buffered standard I/O.
- A partial implementation of libc, containing the minimum set of functions required for ulib/RTLD. Implementing a full libc is, of course, a highly complex task that won't be achieved in forseeable future
- Basic mathematical functions: `sin`, `cos`, `log`, etc.
- A pseudorandom number generator. The kernel provides access to a hardware-based generator via a system call; applications use this once to seed a Permuted Congruential Generator. This is a modern, efficient PRNG that outperforms both the Mersenne Twister and the standard Linear Congruential Generator.
- xxHash64 and xxHash32 hash functions.
- An API for date and time operations. Similar to Windows, the system treats the CMOS time as local time. Internally, the kernel stores time in UTC, utilizing time zone information provided by the user; it can supply applications with either local time or UTC.
- A nanosecond-resolution monotonic timer. Applications can retrieve the time elapsed since system startup in nanoseconds or milliseconds. Functions are also implemented for handling time in fractional seconds and larger units.
- String manipulation functions, including a custom dynamic string type (`String`), UTF-8 and UTF-16 encoding/decoding, and string formatting.
- A high-level API for file operations.
- A high-speed JSON parser.
- A graphics protocol that allows to create GUI applications. The kernel itself does not do any rendering; instead, it allocates shared memory for application surfaces and manages an event queue. Rendering is handled by a graphics server (which manages the windows) and the individual windowed applications. This is somewhat similar to Wayland on Linux, with the distinction that the protocol is implemented within the kernel.
- Loading TGA images.
- Loading and rendering glyphs from TrueType Font files.
