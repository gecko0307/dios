# Threads

Thread is spawned with a `uthreadCreate` ulib function which does the `SYS_THREAD_CREATE` syscall.

Threads share their process address space, heap, current directory, open-file table, stdout, and graphics resources. Each gets a separate 64 KiB user stack and kernel stack. A process can create at most 64 additional threads. `SYS_EXIT` and killing a process terminate all its threads; a thread that returns through its supplied return stub exits with code 0. Kernel execution remains single-CPU and non-preemptive.

Thread-local storage and user-side synchronization primitives are not implemented yet, so applications must avoid simultaneous shared-state access.
