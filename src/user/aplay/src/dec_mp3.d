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
module dec_mp3;

import ulib.audio;
import stream;
import audioformats.minimp3;
public import audioformats.minimp3: MINIMP3_MAX_SAMPLES_PER_FRAME;

private enum uint MP3_BUF_BYTES = 16384;

__gshared mp3dec_t dec;
__gshared ubyte[MP3_BUF_BYTES] inBuf;
__gshared float[MINIMP3_MAX_SAMPLES_PER_FRAME] floatBuf;
__gshared size_t bufUsed;
__gshared uint mp3Rate;
__gshared uint mp3Channels;

private void copyBytes(ubyte* dst, const(ubyte)* src, size_t len) @nogc nothrow
{
    for (size_t i = 0; i < len; i++)
        dst[i] = src[i];
}

private void floatToS16(const(float)* src, short* dst, size_t totalSamples) @nogc nothrow
{
    for (size_t i = 0; i < totalSamples; i++)
    {
        float x = src[i];
        if (!(x == x))
            dst[i] = 0;
        else if (x >= 1.0f)
            dst[i] = 32767;
        else if (x <= -1.0f)
            dst[i] = -32768;
        else
            dst[i] = cast(short)(x * 32767.0f);
    }
}

// Matches ID3v2 header ("ID3") or MPEG-1/2/2.5 Layer 1/2/3 frame sync word
private bool mp3Probe(const(ubyte)* h, size_t len)
{
    if (len >= 3 && h[0] == 'I' && h[1] == 'D' && h[2] == '3')
        return true;
    if (len >= 4)
        return hdr_valid(h) != 0;
    return false;
}

// Skips any ID3v2 tag at the start of the stream (even if > 16 KiB)
private bool skipId3v2(ref StreamReader sr)
{
    const(ubyte)* head;
    if (sr.peek(&head, 10) < 10)
        return true;

    if (head[0] == 'I' && head[1] == 'D' && head[2] == '3')
    {
        // Syncsafe 28-bit integer in bytes 6..9
        ulong tagSize = (cast(ulong)(head[6] & 0x7F) << 21) |
                        (cast(ulong)(head[7] & 0x7F) << 14) |
                        (cast(ulong)(head[8] & 0x7F) << 7)  |
                         cast(ulong)(head[9] & 0x7F);
        // Bit 4 of flags (byte 5) indicates a 10-byte footer
        ulong total = 10 + tagSize + ((head[5] & 0x10) ? 10 : 0);
        return sr.skipBytes(total);
    }
    return true;
}

// Decodes one frame and writes its PCM output into `dst` (used by both open and decode)
private int decodeNextFrame(ref StreamReader sr, short[] dst, out mp3dec_frame_info_t info, out string err)
{
    err = null;
    while (true)
    {
        if (!sr.eof && bufUsed < inBuf.length)
        {
            size_t got = 0;
            if (!sr.read(inBuf[bufUsed .. inBuf.length], got))
            {
                err = "read error";
                return -1;
            }
            bufUsed += got;
        }

        if (bufUsed == 0)
            return 0;

        int frames = mp3dec_decode_frame(&dec, inBuf.ptr, cast(int)bufUsed, floatBuf.ptr, &info);

        if (info.frame_bytes > 0)
        {
            size_t consumed = cast(size_t)info.frame_bytes;
            if (consumed >= bufUsed)
            {
                bufUsed = 0;
            }
            else
            {
                bufUsed -= consumed;
                copyBytes(inBuf.ptr, inBuf.ptr + consumed, bufUsed);
            }
        }
        else if (frames == 0)
        {
            if (sr.eof)
                return 0;
            size_t drop = bufUsed / 2;
            bufUsed -= drop;
            copyBytes(inBuf.ptr, inBuf.ptr + drop, bufUsed);
            continue;
        }

        if (frames > 0)
        {
            size_t samples = cast(size_t)frames * cast(size_t)info.channels;
            if (samples > dst.length)
            {
                err = "output buffer too small";
                return -1;
            }
            floatToS16(floatBuf.ptr, dst.ptr, samples);
            return frames;
        }
    }
}

// Stashes the first decoded frame so `mp3Open` can inspect sampleRate/channels without losing audio
__gshared short[MINIMP3_MAX_SAMPLES_PER_FRAME] firstFrameBuf;
__gshared int firstFrameCount;

private string mp3Open(ref StreamReader sr, out TrackInfo info)
{
    mp3dec_init(&dec);
    bufUsed = 0;
    firstFrameCount = 0;

    if (!skipId3v2(sr))
        return "cannot skip ID3v2 header";

    mp3dec_frame_info_t finfo;
    string err;
    int frames = decodeNextFrame(sr, firstFrameBuf[], finfo, err);
    if (frames < 0)
        return err;
    if (frames == 0)
        return "no MP3 audio frames found";

    if (finfo.channels < 1 || finfo.channels > 2)
        return "unsupported number of channels";
    if (finfo.hz < AUDIO_STREAM_MIN_RATE || finfo.hz > AUDIO_STREAM_MAX_RATE)
        return "unsupported sample rate";

    mp3Rate = cast(uint)finfo.hz;
    mp3Channels = cast(uint)finfo.channels;
    firstFrameCount = frames;

    info.sampleRate = mp3Rate;
    info.channels = mp3Channels;
    info.durationSec = ulong.max;
    info.formatDesc = "MPEG Audio";
    return null;
}

private int mp3Decode(ref StreamReader sr, short[] dst, out string err)
{
    err = null;
    if (firstFrameCount > 0)
    {
        int frames = firstFrameCount;
        firstFrameCount = 0;
        size_t samples = cast(size_t)frames * mp3Channels;
        for (size_t i = 0; i < samples; i++)
            dst[i] = firstFrameBuf[i];
        return frames;
    }

    mp3dec_frame_info_t finfo;
    int frames = decodeNextFrame(sr, dst, finfo, err);
    if (frames > 0 && (cast(uint)finfo.hz != mp3Rate || cast(uint)finfo.channels != mp3Channels))
    {
        err = "mid-stream format change is not supported";
        return -1;
    }
    return frames;
}

immutable Decoder MP3_DECODER = Decoder("MP3", &mp3Probe, &mp3Open, &mp3Decode);
