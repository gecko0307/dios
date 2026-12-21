# Audio

DIOS implements a lock-free client-server audio stack. The kernel itself doesn't mix or play any sounds, it only manages audio hardware and passes data to it. Mixing, resampling and setting per-application volume is done in a user-space audio server process (`sysaudio`), which becomes the sole owner of the audio device. Each client application creates a stream, which is backed by an SPSC ring buffer mapped to both the client's and the server's address spaces, paired with cache-line padding and atomic acquire/release semantics. It is the cleanest and lowest-latency pattern for data exchange. The client writes frames of PCM data into the ring and advances `writePos`; the server reads them, mixes, and advances `readPos`. No system call is needed per write, and the kernel never touches the data. Since each position has only one writer, no CAS loops are required, only `atomicLoad` and `atomicStore` with proper memory barriers.

Each process can have up to 8 streams. Total maximum of streams in the system is 32.

## Audio Protocol API

TODO
