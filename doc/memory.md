# Memory

## Functions

`void* ubrk(void* newBreak)`

## ulib.sys.dios.alloc

Heap allocator like C's `malloc`/`free`. Thread-safe.

**Warning**: do not mix direct low-level `ubrk` / `SYS_BRK` calls with allocator operations!

`void* umalloc(size_t size)`

`void* ucalloc(size_t count, size_t size)`

`void* urealloc(void* ptr, size_t size)`

`void ufree(void* ptr)`

`bool uheapGetStats(UHeapStats* stats)`

## ulib.sys.dios.mem

Memory helper functions.

`void* memset(void* dst, int c, size_t n)`

`void* memcpy(void* dst, const(void)* src, size_t n)`

`void* memmove(void* dst, const(void)* src, size_t n)`

`int memcmp(const(void)* vl, const(void)* vr, size_t n)`

`size_t ustrlen(const(char)* s)`

`size_t alignUp(size_t value, size_t alignment)`

`size_t alignDown(size_t a, size_t alignment)`
