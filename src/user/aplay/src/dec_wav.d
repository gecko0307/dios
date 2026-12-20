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
module dec_wav;

import ulib.audio;
import stream;

private enum uint WAVE_FORMAT_PCM        = 1;
private enum uint WAVE_FORMAT_IEEE_FLOAT = 3;
private enum uint WAVE_FORMAT_EXTENSIBLE = 0xFFFE;
private enum uint MAX_CHANNELS           = 8;
private enum uint MAX_FRAME_BYTES        = MAX_CHANNELS * 4;
private enum uint WAV_CHUNK_FRAMES       = 512;

private struct WavState
{
    uint tag;
    uint channels;
    uint outChannels;
    uint sampleRate;
    uint bits;
    uint blockAlign;
    ulong remainingBytes;
}

__gshared WavState wav;
__gshared ubyte[WAV_CHUNK_FRAMES * MAX_FRAME_BYTES] rawBuf;
__gshared ubyte[64] fmtHeader;

private uint le16(const(ubyte)* p) @nogc nothrow
{
    return p[0] | (p[1] << 8);
}

private uint le32(const(ubyte)* p) @nogc nothrow
{
    return p[0] | (p[1] << 8) | (p[2] << 16) | (p[3] << 24);
}

private bool wavProbe(const(ubyte)* h, size_t len)
{
    if (len < 12)
        return false;
    return h[0] == 'R' && h[1] == 'I' && h[2] == 'F' && h[3] == 'F' &&
           h[8] == 'W' && h[9] == 'A' && h[10] == 'V' && h[11] == 'E';
}

private string wavOpen(ref StreamReader sr, out TrackInfo info)
{
    wav = WavState.init;

    ubyte[12] riff;
    if (!sr.readExact(riff.ptr, 12))
        return "cannot read RIFF header";

    bool haveFmt = false;
    while (true)
    {
        ubyte[8] ch;
        if (!sr.readExact(ch.ptr, 8))
            return haveFmt ? "no sound data in the file" : "no format chunk in the file";
        uint size = le32(ch.ptr + 4);

        if (ch[0] == 'f' && ch[1] == 'm' && ch[2] == 't' && ch[3] == ' ')
        {
            if (size < 16)
                return "bad format chunk";
            uint take = size < fmtHeader.length ? size : cast(uint)fmtHeader.length;
            if (!sr.readExact(fmtHeader.ptr, take))
                return "cannot read format chunk";
            if (size > take && !sr.skipBytes(size - take))
                return "cannot skip extra format bytes";
            if (size & 1)
                sr.skipBytes(1);

            wav.tag = le16(fmtHeader.ptr);
            wav.channels = le16(fmtHeader.ptr + 2);
            wav.sampleRate = le32(fmtHeader.ptr + 4);
            wav.bits = le16(fmtHeader.ptr + 14);
            if (wav.tag == WAVE_FORMAT_EXTENSIBLE)
            {
                if (take < 26)
                    return "bad extensible format chunk";
                wav.tag = le16(fmtHeader.ptr + 24);
            }
            haveFmt = true;
        }
        else if (ch[0] == 'd' && ch[1] == 'a' && ch[2] == 't' && ch[3] == 'a')
        {
            if (!haveFmt)
                return "no format chunk before data";
            wav.remainingBytes = (size == 0 || size == 0xFFFFFFFF) ? ulong.max : size;
            break;
        }
        else
        {
            if (!sr.skipBytes(cast(ulong)size + (size & 1)))
                return haveFmt ? "no sound data in the file" : "no format chunk in the file";
        }
    }

    if (wav.tag != WAVE_FORMAT_PCM && wav.tag != WAVE_FORMAT_IEEE_FLOAT)
        return "unsupported encoding (only PCM and float)";
    if (wav.channels < 1 || wav.channels > MAX_CHANNELS)
        return "unsupported number of channels";
    if (wav.sampleRate < AUDIO_STREAM_MIN_RATE || wav.sampleRate > AUDIO_STREAM_MAX_RATE)
        return "unsupported sample rate";

    bool ok = (wav.tag == WAVE_FORMAT_PCM)
        ? (wav.bits == 8 || wav.bits == 16 || wav.bits == 24 || wav.bits == 32)
        : (wav.bits == 32);
    if (!ok)
        return "unsupported sample size";

    wav.blockAlign = wav.channels * (wav.bits / 8);
    wav.outChannels = wav.channels == 1 ? 1 : 2;

    info.sampleRate = wav.sampleRate;
    info.channels = wav.outChannels;
    info.durationSec = (wav.remainingBytes != ulong.max)
        ? (wav.remainingBytes / wav.blockAlign / wav.sampleRate)
        : ulong.max;
    info.formatDesc = (wav.tag == WAVE_FORMAT_IEEE_FLOAT) ? "32-bit float" : "PCM";
    return null;
}

private short sampleToS16(const(ubyte)* p, uint bits, bool isFloat) @nogc nothrow
{
    if (isFloat)
    {
        uint u = le32(p);
        float x = *cast(float*)&u;
        if (!(x == x)) return 0;
        if (x >= 1.0f) return 32767;
        if (x <= -1.0f) return -32768;
        return cast(short)(x * 32767.0f);
    }
    switch (bits)
    {
        case 8:  return cast(short)((cast(int)p[0] - 128) << 8);
        case 16: return cast(short)le16(p);
        case 24: return cast(short)le16(p + 1);
        default: return cast(short)le16(p + 2);
    }
}

private int wavDecode(ref StreamReader sr, short[] dst, out string err)
{
    err = null;
    if (wav.remainingBytes == 0)
        return 0;

    uint maxFrames = cast(uint)(dst.length / wav.outChannels);
    uint bufMax = cast(uint)(rawBuf.length / wav.blockAlign);
    if (maxFrames > bufMax)
        maxFrames = bufMax;

    size_t want = cast(size_t)maxFrames * wav.blockAlign;
    if (wav.remainingBytes < want)
        want = cast(size_t)wav.remainingBytes;

    size_t got = 0;
    if (!sr.read(rawBuf[0 .. want], got))
    {
        err = "read error";
        return -1;
    }

    uint frames = cast(uint)(got / wav.blockAlign);
    if (frames == 0)
        return 0;

    if (wav.remainingBytes != ulong.max)
        wav.remainingBytes -= got;

    uint sampleBytes = wav.bits / 8;
    bool isFloat = wav.tag == WAVE_FORMAT_IEEE_FLOAT;
    for (uint i = 0; i < frames; i++)
    {
        const(ubyte)* f = rawBuf.ptr + cast(size_t)i * wav.blockAlign;
        dst[i * wav.outChannels] = sampleToS16(f, wav.bits, isFloat);
        if (wav.outChannels == 2)
            dst[i * 2 + 1] = sampleToS16(f + sampleBytes, wav.bits, isFloat);
    }

    return cast(int)frames;
}

immutable Decoder WAV_DECODER = Decoder("WAV", &wavProbe, &wavOpen, &wavDecode);
