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

/*
 * wavplay: plays WAV files through the audio server (sysaudio).
 *
 *     wavplay [-v PERCENT] FILE...
 *
 * Reads the file sequentially (there is no seeking) and converts it to what the server takes (16 bit): PCM of
 * 8, 16, 24 and 32 bits and 32 bit float, one or two channels (a file with more channels plays its first two).
 * The sound is written into the stream's shared ring as the ring empties, so a long file takes no more
 * memory than the ring, and the server resamples it to the device's rate.
 */
module main;

import ulib.core.io;
import ulib.core.conv;
import ulib.core.file;
import ulib.sys.dios;
import ulib.audio;

enum uint WAVE_FORMAT_PCM        = 1;
enum uint WAVE_FORMAT_IEEE_FLOAT = 3;
enum uint WAVE_FORMAT_EXTENSIBLE = 0xFFFE;

enum uint MAX_CHANNELS = 8;
enum uint CHUNK_FRAMES = 512;       // frames read from the file at a time (the most)
enum uint MAX_FRAME_BYTES = MAX_CHANNELS * 4;
enum uint PAUSE_MS = 5;             // how long to wait for room in the ring
enum ulong STALL_MS = 3000;         // no room for this long: the server is not there

struct WavInfo
{
    uint tag;               // WAVE_FORMAT_PCM or WAVE_FORMAT_IEEE_FLOAT
    uint channels;
    uint sampleRate;
    uint bits;              // per sample in the file
    uint blockAlign;        // bytes per frame in the file
    ulong dataBytes;        // ulong.max: unknown, until the end of the file
}

__gshared ubyte[CHUNK_FRAMES * MAX_FRAME_BYTES] fileBuf;
__gshared short[CHUNK_FRAMES * 2] pcmBuf;
__gshared ubyte[64] header;

private uint le16(const(ubyte)* p) @nogc nothrow
{
    return p[0] | (p[1] << 8);
}

private uint le32(const(ubyte)* p) @nogc nothrow
{
    return p[0] | (p[1] << 8) | (p[2] << 16) | (p[3] << 24);
}

// Reads exactly `len` bytes
private bool readExact(ref File f, ubyte* dst, size_t len)
{
    if (len == 0)
        return true;
    auto r = f.read(dst[0 .. len]);
    return r.success && r.value == len;
}

// Reads and drops `len` bytes (there is no seek)
private bool skipBytes(ref File f, ulong len)
{
    ubyte[256] scratch;
    while (len > 0)
    {
        size_t n = len < scratch.length ? cast(size_t)len : scratch.length;
        if (!readExact(f, scratch.ptr, n))
            return false;
        len -= n;
    }
    return true;
}

// Reads the RIFF headers up to the first byte of sound. Returns an error text, or null if all is well.
private string readHeaders(ref File f, WavInfo* info)
{
    ubyte[12] riff;
    if (!readExact(f, riff.ptr, 12))
        return "cannot read the file";
    if (riff[0] != 'R' || riff[1] != 'I' || riff[2] != 'F' || riff[3] != 'F' ||
        riff[8] != 'W' || riff[9] != 'A' || riff[10] != 'V' || riff[11] != 'E')
        return "not a WAV file";

    bool haveFmt = false;
    while (true)
    {
        ubyte[8] ch;
        if (!readExact(f, ch.ptr, 8))
            return haveFmt ? "no sound data in the file" : "no format chunk in the file";
        uint size = le32(ch.ptr + 4);

        if (ch[0] == 'f' && ch[1] == 'm' && ch[2] == 't' && ch[3] == ' ')
        {
            if (size < 16)
                return "bad format chunk";
            uint take = size < header.length ? size : cast(uint)header.length;
            if (!readExact(f, header.ptr, take))
                return "cannot read the file";
            if (size > take && !skipBytes(f, size - take))
                return "cannot read the file";
            if (size & 1)
                skipBytes(f, 1);

            info.tag = le16(header.ptr);
            info.channels = le16(header.ptr + 2);
            info.sampleRate = le32(header.ptr + 4);
            info.bits = le16(header.ptr + 14);
            if (info.tag == WAVE_FORMAT_EXTENSIBLE)
            {
                if (take < 26)
                    return "bad format chunk";
                info.tag = le16(header.ptr + 24);   // the first two bytes of the sub-format GUID
            }
            haveFmt = true;
        }
        else if (ch[0] == 'd' && ch[1] == 'a' && ch[2] == 't' && ch[3] == 'a')
        {
            if (!haveFmt)
                return "no format chunk before the data";
            // A streamed file does not know its size: 0 or all ones
            info.dataBytes = (size == 0 || size == 0xFFFFFFFF) ? ulong.max : size;
            return null;
        }
        else
        {
            // LIST, fact, cue, ...: not needed (chunks are padded to even size)
            if (!skipBytes(f, cast(ulong)size + (size & 1)))
                return haveFmt ? "no sound data in the file" : "no format chunk in the file";
        }
    }
}

private string checkFormat(WavInfo* info)
{
    if (info.tag != WAVE_FORMAT_PCM && info.tag != WAVE_FORMAT_IEEE_FLOAT)
        return "unsupported encoding (only PCM and float)";
    if (info.channels < 1 || info.channels > MAX_CHANNELS)
        return "unsupported number of channels";
    if (info.sampleRate < AUDIO_STREAM_MIN_RATE || info.sampleRate > AUDIO_STREAM_MAX_RATE)
        return "unsupported sample rate";
    bool ok = false;
    if (info.tag == WAVE_FORMAT_PCM)
        ok = info.bits == 8 || info.bits == 16 || info.bits == 24 || info.bits == 32;
    else
        ok = info.bits == 32;
    if (!ok)
        return "unsupported sample size";
    info.blockAlign = info.channels * (info.bits / 8);
    return null;
}

// One sample of the file as signed 16 bit
private short sampleToS16(const(ubyte)* p, uint bits, bool isFloat) @nogc nothrow
{
    if (isFloat)
    {
        uint u = le32(p);
        float x = *cast(float*)&u;
        if (!(x == x))
            return 0;                   // NaN
        if (x >= 1.0f)
            return 32767;
        if (x <= -1.0f)
            return -32768;
        return cast(short)(x * 32767.0f);
    }
    switch (bits)
    {
        case 8:  return cast(short)((cast(int)p[0] - 128) << 8);    // 8 bit WAV is unsigned
        case 16: return cast(short)le16(p);
        case 24: return cast(short)le16(p + 1);                     // the top two bytes
        default: return cast(short)le16(p + 2);
    }
}

// Converts `frames` frames of the file's format to the stream's (16 bit, mono or stereo)
private void convert(const(WavInfo)* info, const(ubyte)* src, uint frames, short* dst, uint outChannels) @nogc nothrow
{
    uint bytes = info.bits / 8;
    bool isFloat = info.tag == WAVE_FORMAT_IEEE_FLOAT;
    for (uint i = 0; i < frames; i++)
    {
        const(ubyte)* f = src + cast(size_t)i * info.blockAlign;
        dst[i * outChannels] = sampleToS16(f, info.bits, isFloat);
        if (outChannels == 2)
            dst[i * 2 + 1] = sampleToS16(f + bytes, info.bits, isFloat);
    }
}

private void printTime(ulong seconds)
{
    printFmt("{0}:", cast(uint)(seconds / 60));
    uint s = cast(uint)(seconds % 60);
    if (s < 10)
        printStr("0");
    printFmt("{0}", s);
}

// Plays one file. Returns 0 on success.
private int play(string path, int volume)
{
    auto opened = File.open(path, FileAccessMode.Read);
    if (!opened.success)
    {
        printFmtLn("wavplay: cannot open {0}", path);
        return 1;
    }
    File f = opened.value;

    WavInfo info;
    string err = readHeaders(f, &info);
    if (err is null)
        err = checkFormat(&info);
    if (err !is null)
    {
        printFmtLn("wavplay: {0}: {1}", path, err);
        f.close();
        return 1;
    }

    uint outChannels = info.channels == 1 ? 1 : 2;

    // About half a second of room, so the sound goes on while the file system is busy
    UAudioStream strm;
    strm.sampleRate = info.sampleRate;
    strm.channels = cast(ubyte)outChannels;
    strm.format = AUDIO_FMT_S16LE;
    strm.capacityFrames = info.sampleRate / 2;
    int rc = uauStreamCreate(&strm);
    if (rc != AUDIO_OK)
    {
        if (rc == AUDIO_ENOSERVER)
            printLn("wavplay: no audio server is running (start it with `audio start`)");
        else
            printFmtLn("wavplay: cannot create a stream (error code {0})", rc);
        f.close();
        return 1;
    }
    AudioRingView ring = audioRingProducer(&strm);
    if (ring.ring is null)
    {
        printLn("wavplay: the kernel gave a bad stream");
        uauStreamDestroy(strm.id);
        f.close();
        return 1;
    }

    printFmt("{0}: {1} Hz, {2} ch, {3} bit", path, info.sampleRate, info.channels, info.bits);
    if (info.dataBytes != ulong.max)
    {
        printStr(", ");
        printTime(info.dataBytes / info.blockAlign / info.sampleRate);
    }
    printStr("\n");

    if (volume >= 0)
    {
        UAudioEvent req;
        req.type = AUDIO_EV_REQ_VOLUME;
        req.a = volume;
        uauSend(strm.id, &req);
    }

    ulong remaining = info.dataBytes;
    bool ok = true;
    bool serverLost = false;
    ulong lastProgress = uticks();
    uint maxFrames = cast(uint)(fileBuf.length / info.blockAlign);
    if (maxFrames > CHUNK_FRAMES)
        maxFrames = CHUNK_FRAMES;

    while (ok && remaining != 0)
    {
        size_t want = cast(size_t)maxFrames * info.blockAlign;
        if (remaining < want)
            want = cast(size_t)remaining;
        auto r = f.read(fileBuf[0 .. want]);
        if (!r.success)
        {
            printFmtLn("wavplay: {0}: read error", path);
            ok = false;
            break;
        }
        uint frames = cast(uint)(r.value / info.blockAlign);    // a partial frame at the end is dropped
        if (frames == 0)
            break;                                              // the end of the file
        if (remaining != ulong.max)
            remaining -= r.value;

        convert(&info, fileBuf.ptr, frames, pcmBuf.ptr, outChannels);

        // Into the ring, as the room comes
        uint done = 0;
        while (done < frames)
        {
            uint room = audioRingFree(&ring);
            if (room == 0)
            {
                if (uticks() - lastProgress > STALL_MS)
                {
                    printLn("wavplay: the audio server does not respond");
                    ok = false;
                    break;
                }
                UAudioEvent ev;
                int got = uauPoll(&ev, PAUSE_MS);               // sleeps; wakes on events
                if (got < 0 || (got == 1 && ev.type == AUDIO_EV_SERVER && ev.a == 0))
                {
                    printLn("wavplay: the audio server has stopped");
                    serverLost = true;
                    ok = false;
                    break;
                }
                continue;
            }
            uint n = frames - done;
            if (n > room)
                n = room;
            uint w = audioRingWrite(&ring, cast(const(ubyte)*)(pcmBuf.ptr + cast(size_t)done * outChannels), n);
            done += w;
            if (w > 0)
            {
                uauStreamCommit(strm.id);
                lastProgress = uticks();
            }
        }
    }
    f.close();

    if (ok)
    {
        // Wait until it has all been played: we cannot know that without asking
        UAudioEvent req;
        req.type = AUDIO_EV_REQ_DRAIN;
        if (uauSend(strm.id, &req) == AUDIO_OK)
        {
            ulong deadline = uticks() + 3000;           // the ring holds up to 0.5 s, the device 60 ms: plenty
            bool drained = false;
            while (!drained)
            {
                ulong now = uticks();
                if (now >= deadline)
                    break;
                UAudioEvent ev;
                int got = uauPoll(&ev, cast(long)(deadline - now));
                if (got < 0)
                    break;
                if (got == 1 && ev.type == AUDIO_EV_DRAINED)
                    drained = true;
                else if (got == 1 && ev.type == AUDIO_EV_SERVER && ev.a == 0)
                    break;
            }
        }
    }

    if (!serverLost)
        uauStreamDestroy(strm.id);
    return ok ? 0 : 1;
}

private void usage()
{
    printLn("Usage: wavplay [-v PERCENT] FILE...");
}

int main(string[] args)
{
    int volume = -1;
    size_t i = 0;
    if (i + 1 < args.length && args[i] == "-v")
    {
        long v;
        if (!parseLong(args[i + 1], v) || v < 0 || v > 100)
        {
            usage();
            return 2;
        }
        volume = cast(int)v;
        i += 2;
    }
    if (i >= args.length)
    {
        usage();
        return 2;
    }

    int status = 0;
    for (; i < args.length; i++)
        if (play(args[i], volume) != 0)
            status = 1;
    return status;
}
