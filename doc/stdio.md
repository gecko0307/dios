# Standard Input/Output

Standard input/output (stdio) is a kernel mechanism that allows processes to stream raw bytes of data to other processes. It abstracts the notion of a console input/output, enabling programs to implement their own I/O devices. A simplest example is a terminal emulator - a program that allows the user to interact with the operating system via text commands. A terminal emulator creates an I/O channel for each console program it executes and prints the output in the window. A console program itself doesn't know how to communicate with the terminal or the window system, it only outputs text using the "uwrite" system call.

DIOS implements stdio using special kernel objects known as channels. Any program can create a channel and pass it to a `uspawn` call to read the output of the spawned process. It can also write key codes to the channel to emulate keyboard input for that process.

## Functions

These functions are wrappers of the corresponding system calls.

`void uwrite(const(char)* s, size_t n)` - writes a string to the standard output. Where that is depends on how the program was started: the kernel shell, or a channel created by a terminal emulator. Blocks while a channel's buffer is full.

`int ugetkey(bool block)` - returns currently pressed key (ASCII, Enter = 10, or `KEY_*`).  Non-blocking call returns -1 immediately if no key is pressed.

`int ugetscancode(bool block)` - analogous to `ugetkey`, but returns Set-1 make key code instead of ASCII.

`void uclear()` - clears the standard output. On a terminal channel this sends a form feed (12) and the terminal decides what it does.

`int chCreate()` - creates an output channel that the current process may read. Returns its ID (> 0), or -1 if there is no room for another one.

`long chRead(int ch, void* buf, size_t n)` - takes up to `n` bytes that processes wrote to the channel. Does not wait, returns the number of bytes (0 = nothing there right now), or -1 if the channel doesn't belong to the current process or is gone. The bytes are raw: `\n`, 8 (backspace) and 12 (clear) are yours to interpret.

`long chWrite(int ch, const(void)* buf, size_t n)` - sends keys to the processes that write to the given channel. This is what their `ugetkey`/`ugetscancode` return. Returns `n`, 0 if there is no room for them now, or -1 if the channel doesn't belong to the current process or is gone. Processes on the same channel share this input.

`bool chSendKey(int ch, int key)` - sends one key for the processes of the channel. Returns `false` if it was not taken.

`bool chSendKeyEvent(int ch, int key, int scancode)` - sends one key value and Set-1 make code for `ugetkey` and `ugetscancode`. A negative key is scan-code-only.

`int chWriters(int ch)` - returns number of processes that are writing to the channel now, or -1 on error.

`int chClose(int ch)` - closes the channel. Processes still writing to it lose their output (their writes fail). The channel is also closed when its host process exits.

## ulib.sys.dios.io

DIOS provides a higher-level output functions to print variables of different types.

`void uputs(const(char)* s)` - prints a zero-terminated string.

`void uputs_b(const(char)* s)` - [buffered] prints a zero-terminated string.

`void uputc(char c)` - prints a single ASCII character.

`void uputc_b(char c)` - [buffered] prints a single ASCII character.

`void uputu(ulong v)` - prints an unsigned 64-bit integer.

`void uputu_b(ulong v)` - [buffered] prints an unsigned 64-bit integer.

`void uputi(long v)` - prints a signed 64-bit integer.

`void uputi_b(long v)` - [buffered] prints a signed 64-bit integer.

`void uputhex(ulong v)` - prints an unsigned 64-bit integer in hexadecimal format.

`void uputhex_b(ulong v)` - [buffered] prints an unsigned 64-bit integer in hexadecimal format.

`void uputf(double v, uint precision = 6)` - prints a double-precision floating-point value.

`void uputf_b(double v, uint precision = 6)` - [buffered] prints a double-precision floating-point value.

`void uflush_b()` - prints the output buffer content and clears it.

`int uprintf(const(char)* fmt, ...)` - prints a formatted zero-terminated string. Supports the following format specifiers:

- `%c` = `char`
- `%s` = `const(char)*`, zero-terminated
- `%.*s` = `const(char)*`, `int` byte length
- `%d` = `long`
- `%u` = `ulong`
- `%x` = `ulong` or `uint` in hexadecimal format. `%0Nx` prints N padding zeroes
- `%f` = `double` with the current precition (default 6, set with `setStdoutFloatPrecision`).

`uput*` functions are available in two forms: buffered (`_b`) and immediate. Buffered calls store output in a ring buffer and `uflush_b` sends it to the kernel. The buffer is protected across threads; separate calls may still interleave. `uprintf` formats and flushes under one lock, keeping each call's output together. Raw `uwrite` calls bypass this lock.
