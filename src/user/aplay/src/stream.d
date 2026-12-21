/*
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the software
to the public domain. We make this dedication for the benefit of the
public at large and to the detriment of our heirs and successors.
We intend this dedication to be an overt act of relinquishment in 
perpetuity of all present and future rights to this software under
copyright law.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR
OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

For more information, please refer to <https://unlicense.org>
*/
module stream;

import ulib.core.file;

enum uint PROBE_MAX_BYTES = 1088;

// Sequential file wrapper that allows non-destructive peeking at the start of a stream
struct StreamReader
{
    File file;
    ubyte[PROBE_MAX_BYTES] probeBuf;
    size_t probeLen;
    size_t probePos;
    bool eof;

    void init(File f)
    {
        file = f;
        probeLen = 0;
        probePos = 0;
        eof = false;
    }

    // Fills up to `want` bytes into probeBuf without consuming them
    size_t peek(const(ubyte)** outPtr, size_t want)
    {
        if (want > probeBuf.length)
            want = probeBuf.length;

        while (probeLen < want && !eof)
        {
            auto r = file.read(probeBuf[probeLen .. want]);
            if (!r.success || r.value == 0)
            {
                eof = true;
                break;
            }
            probeLen += r.value;
        }
        *outPtr = probeBuf.ptr;
        return probeLen;
    }

    // Reads up to dst.length bytes, draining buffered probe bytes first
    bool read(ubyte[] dst, out size_t bytesRead)
    {
        bytesRead = 0;
        if (dst.length == 0)
            return true;

        if (probePos < probeLen)
        {
            size_t avail = probeLen - probePos;
            size_t take = dst.length < avail ? dst.length : avail;
            for (size_t i = 0; i < take; i++)
                dst[i] = probeBuf[probePos + i];
            probePos += take;
            bytesRead += take;
            if (bytesRead == dst.length)
                return true;
        }

        if (eof)
            return true;

        auto r = file.read(dst[bytesRead .. $]);
        if (!r.success)
            return false;
        if (r.value == 0)
            eof = true;
        bytesRead += r.value;
        return true;
    }

    bool readExact(ubyte* dst, size_t len)
    {
        size_t total = 0;
        while (total < len)
        {
            size_t got = 0;
            if (!read(dst[total .. len], got) || got == 0)
                return false;
            total += got;
        }
        return true;
    }

    bool skipBytes(ulong len)
    {
        ubyte[256] scratch;
        while (len > 0)
        {
            size_t n = len < scratch.length ? cast(size_t)len : scratch.length;
            if (!readExact(scratch.ptr, n))
                return false;
            len -= n;
        }
        return true;
    }
}

struct TrackInfo
{
    uint sampleRate;
    uint channels;          // 1 or 2
    ulong durationSec;      // ulong.max if unknown (e.g., VBR MP3 or streamed WAV)
    string formatDesc;      // optional short label, e.g., "16 bit" or "Layer 3"
}

struct Decoder
{
    string name;
    bool function(const(ubyte)* head, size_t len) probe;
    string function(ref StreamReader sr, out TrackInfo info) open;
    // Decodes next chunk into `dst` (interleaved S16LE).
    // Returns frames decoded (> 0), 0 on clean EOF, or < 0 on decode error (sets `err`).
    int function(ref StreamReader sr, short[] dst, out string err) decode;
}
