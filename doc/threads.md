# Threads

Threads allow to execute functions of a program in parallel, like if they were separate programs. The distinction is that threads belong to a host process and share an address space, heap, current directory, open-file table, I/O channel, and graphics resources with the host process. Each thread gets a separate 64 KiB user stack and kernel stack. A single process can create at most 64 threads.

Threads are joinable. `uthreadJoin` returns 0 on success and optionally writes the thread's exit code. Calling `uexit` still terminates the whole process, while `uthreadExit` ends only the calling thread. Thread entry functions that return automatically exit with code 0.

Thread-local storage is not implemented yet, so applications must avoid simultaneous shared global state access.

## Functions

`int uthreadCreate(UThreadFunction entry, void* arg)` - 

`void uthreadExit(long code)` - 

`int uthreadJoin(uint tid, long* result)` - 

`int uthreadCancel(uint tid)` - 

`int uthreadDetach(uint tid)` - 

`int uthreadStatus(uint tid, long* result)` - 

`bool uthreadIsRunning(uint tid)` - 

`uint ugettid()` - 
