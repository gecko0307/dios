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
module dec_mod;

import ulib.audio;
import ulib.sys.dios.alloc;
import ulib.core.file;
import ulib.core.io;
import stream;
import audioformats.pocketmod;

private enum uint MOD_SAMPLE_RATE = 44100;
private enum uint MOD_CHANNELS    = 2;
private enum size_t MOD_FLOAT_CHUNK = 2048;

__gshared pocketmod_context modContext;
__gshared ubyte[] modFileData;
__gshared float[MOD_FLOAT_CHUNK] modFloatBuf;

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

private bool isModTag(const(ubyte)* t) @nogc nothrow
{
    // Standard 4-channel MOD
    if ((t[0] == 'M' && t[1] == '.' && t[2] == 'K' && t[3] == '.') ||
        (t[0] == 'M' && t[1] == '!' && t[2] == 'K' && t[3] == '!') ||
        (t[0] == 'F' && t[1] == 'L' && t[2] == 'T' && (t[3] == '4' || t[3] == '8')))
        return true;

    // "xCHN" (4CHN, 6CHN, 8CHN)
    if (t[1] == 'C' && t[2] == 'H' && t[3] == 'N' && t[0] >= '1' && t[0] <= '9')
        return true;

    // "xxCH" or "xxCN" (10CH..32CH)
    if (t[2] == 'C' && (t[3] == 'H' || t[3] == 'N') &&
        t[0] >= '1' && t[0] <= '3' && t[1] >= '0' && t[1] <= '9')
        return true;

    return false;
}

private bool modProbe(const(ubyte)* h, size_t len)
{
    if (len < 1084)
        return false;
    return isModTag(h + 1080);
}

private string modOpen(ref StreamReader sr, out TrackInfo info)
{
    if (modFileData.ptr !is null)
    {
        ufree(modFileData.ptr);
        modFileData = null;
    }

    FileSizeResult rSize = sr.file.size();
    if (rSize.error != 0)
        return "file read error";

    size_t size = cast(size_t)rSize.value;
    if (size < 1084)
        return "file too small for MOD";

    ubyte* raw = cast(ubyte*)umalloc(size);
    if (raw is null)
        return "out of memory";

    if (!sr.readExact(raw, size))
    {
        ufree(raw);
        return "read error";
    }

    if (pocketmod_init(&modContext, raw, cast(int)size, MOD_SAMPLE_RATE) == 0)
    {
        ufree(raw);
        return "invalid or unsupported MOD file";
    }

    modFileData = raw[0 .. size];

    info.sampleRate = MOD_SAMPLE_RATE;
    info.channels = MOD_CHANNELS;
    info.durationSec = ulong.max;
    info.formatDesc = "ProTracker MOD";
    return null;
}

private int modDecode(ref StreamReader sr, short[] dst, out string err)
{
    err = null;

    if (modFileData.ptr is null)
        return 0;

    size_t maxSamples = dst.length < modFloatBuf.length ? dst.length : modFloatBuf.length;
    maxSamples &= ~cast(size_t)1;
    if (maxSamples == 0)
    {
        err = "output buffer too small";
        return -1;
    }

    int bytesRequested = cast(int)(maxSamples * float.sizeof);
    int bytesRendered = pocketmod_render(&modContext, modFloatBuf.ptr, bytesRequested);
    if (bytesRendered <= 0)
    {
        ufree(modFileData.ptr);
        modFileData = null;
        return 0;
    }

    size_t samplesRendered = cast(size_t)bytesRendered / float.sizeof;
    floatToS16(modFloatBuf.ptr, dst.ptr, samplesRendered);

    return cast(int)(samplesRendered / MOD_CHANNELS);
}

immutable Decoder MOD_DECODER = Decoder("MOD", &modProbe, &modOpen, &modDecode);
