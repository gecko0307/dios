# ulib Runtime Library

ulib is a low-level runtime library for DIOS applications written in D. Most of its functions are libc-like and self-explanatory.

Many functions are prefixed with "u" to avoid conflicts with libc (should libc be introduced in the future), because they are not 100% compatible.

## ulib.dios.sys

DIOS kernel functions.

`void uexit(long code)`

`void uwrite(const(char)* s, size_t n)`

`int ugetkey(bool block)`

`void usleep(ulong ms)`

`ulong uticks()`

`void uyield()`

`int ugetpid()`

`uint ugettid()`

`int uthreadCreate(UThreadFunction entry, void* arg)`

`void uthreadExit(long code)`

`int uthreadJoin(uint tid, long* result)`

`int uthreadCancel(uint tid)`

`int uthreadDetach(uint tid)`

`int uthreadStatus(uint tid, long* result)`

`bool uthreadIsRunning(uint tid)`

`void uclear()`

`void* ubrk(void* newBreak)`

`void udatetime(UDateTime* dt, bool local = false)`

Retrieves UTC time by default, or local time when `local` is true.

`void urandom(void* buffer, size_t size)`

`int uspawn(const(char)* path, const(char)* args, uint stdoutTarget)`

`bool utaskalive(int id)`

`int utaskfind(const(char)* name)`

`long usysstr(char* buf, size_t size, uint strid)`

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

## ulib.dios.alloc

Heap allocator like C's `malloc`/`free`. Thread-safe.

**Warning**: do not mix direct low-level `ubrk` / `SYS_BRK` calls with allocator operations!

`void* umalloc(size_t size)`

`void* ucalloc(size_t count, size_t size)`

`void* urealloc(void* ptr, size_t size)`

`void ufree(void* ptr)`

`bool uheapGetStats(UHeapStats* stats)`

## ulib.dios.mem

Memory helpers.

`void* memset(void* dst, int c, size_t n)`

`void* memcpy(void* dst, const(void)* src, size_t n)`

`void* memmove(void* dst, const(void)* src, size_t n)`

`int memcmp(const(void)* vl, const(void)* vr, size_t n)`

`size_t ustrlen(const(char)* s)`

`size_t alignUp(size_t value, size_t alignment)`

`size_t alignDown(size_t a, size_t alignment)`

## ulib.dios.io

Basic input/output functions.

`void uputs(const(char)* s)`

`void uputs_b(const(char)* s)`

`void uputc(char c)`

`void uputc_b(char c)`

`void uputu(ulong v)`

`void uputu_b(ulong v)`

`void uputi(long v)`

`void uputi_b(long v)`

`void uputhex(ulong v)`

`void uputhex_b(ulong v)`

`void uputf(double v, uint precision = 6)`

`void uputf_b(double v, uint precision = 6)`

`void uflush_b()`

`int uprintf(const(char)* fmt, ...)`

`uput*` functions are available in two forms: buffered (`_b`) and immediate. Buffered calls store output in a shared ring buffer and `uflush_b` sends it to the kernel. The buffer is protected across threads; separate calls may still interleave. `uprintf` formats and flushes under one lock, keeping each call's output together. Raw `uwrite` calls bypass this lock.

`uprintf` supports the following format specifiers:

- `%c` = `char`
- `%s` = `const(char)*`, zero-terminated
- `%.*s` = `const(char)*`, `int` byte length
- `%d` = `long`
- `%u` = `ulong`
- `%x` = `ulong` or `uint` in hexadecimal format. `%0Nx` prints N padding zeroes
- `%f` = `double` with the current precition (default 6, set with `setStdoutFloatPrecision`).


Use `%.*s` to print at most a given number of bytes from a string. The precision argument is an `int`, followed by the string pointer; for example, `uprintf("%.*s", 3, text)` prints at most the first three bytes. A negative precision behaves like `%s`.

Threads are joinable and share their process's address space and process resources. Use the C calling convention for `UThreadFunction`. `uthreadCreate` returns a thread ID or -1; `uthreadJoin` returns 0 on success and optionally writes the thread's exit code. Calling `uexit` still terminates the whole process, while `uthreadExit` ends only the calling thread. Thread entry functions that return automatically exit with
code 0.

Thread-local storage and user-side synchronization primitives are not implemented yet. Protect shared mutable data yourself. ulib output helpers serialize access to their shared output buffer; raw `uwrite` calls bypass that buffer.

## ulib.math

Elementary math functions.

`bool isNaN(T)(T x)`

`int isInfinity(T)(T x)`

`bool signbit(T)(T x)`

`T copysign(T, R)(T mag, R sgn)`

`T abs(T)(T v)`

`T fabs(T)(T x)`

`T fmax(T)(T x, T y)`

`T fmin(T)(T x, T y)`

`T rint(T)(T x)`

`T sqrt(T)(T x)`

`T cbrt(T)(T x)`

`T sin(T)(T x)`

`T cos(T)(T x)`

`T tan(T)(T x)`

`T asin(T)(T x)`

`T acos(T)(T x)`

`T atan(T)(T x)`

`T atan2(T)(T y, T x)`
