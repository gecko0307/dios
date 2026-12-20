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
 * beep: plays a sine tone through the audio server (sysaudio).
 *
 *     beep [HZ [MS]]       default 440 Hz, 300 ms (20..20000 Hz, 1..10000 ms)
 *
 * The same as the kernel shell's `audio beep`, but as an ordinary client of the server: it makes a stream, writes
 * the tone into the stream's shared ring and commits it, then asks the server to say when it has been played.
 * Start the server first (`audio start`), or the shell cannot share the device with it.
 */
module main;

import ulib.core.io;
import ulib.core.conv;
import ulib.sys.dios;
import ulib.audio;
import ulib.math;

enum uint TONE_RATE   = 48000;      // the stream's rate; the server resamples if the device runs at another
enum double TONE_AMP  = 12000.0 / 32768.0;
enum uint CHUNK_FRAMES = 512;
enum ulong STALL_MS   = 2000;       // the ring does not move for this long: the server is not there

enum double TWO_PI = 6.283185307179586;

private bool parseNumber(string s, ulong* value)
{
    long v;
    if (!parseLong(s, v) || v < 0)
        return false;
    *value = cast(ulong)v;
    return true;
}

private void usage()
{
    printLn("Usage: beep [HZ [MS]]");
}

private const(char)[] errorText(int code)
{
    switch (code)
    {
        case AUDIO_EINVAL:   return "invalid argument";
        case AUDIO_ENOMEM:   return "out of memory";
        case AUDIO_ENOSERVER: return "no audio server is running";
        case AUDIO_EBUSY:    return "busy";
        case AUDIO_EPERM:    return "not allowed";
        default:             return "error";
    }
}

int main(string[] args)
{
    ulong freq = 440, ms = 300;

    // The arguments are the numbers; a leading program name (if the runtime passes one) is skipped
    string[] a = args;
    ulong dummy;
    if (a.length > 0 && !parseNumber(a[0], &dummy))
        a = a[1 .. $];
    if (a.length > 2)
    {
        usage();
        return 2;
    }
    if (a.length >= 1 && !parseNumber(a[0], &freq))
    {
        usage();
        return 2;
    }
    if (a.length == 2 && !parseNumber(a[1], &ms))
    {
        usage();
        return 2;
    }
    if (freq < 20 || freq > 20000 || ms < 1 || ms > 10000)
    {
        printLn("beep: frequency 20-20000 Hz, duration 1-10000 ms");
        return 2;
    }
    if (freq * 2 >= TONE_RATE)
    {
        printFmtLn("beep: frequency must be below {0} Hz", TONE_RATE / 2);
        return 2;
    }

    UAudioServerInfo info;
    if (uauServerInfo(&info) != AUDIO_OK || (info.flags & AUDIO_SRV_RUNNING) == 0)
    {
        printLn("beep: no audio server is running (start it with `audio start`)");
        return 1;
    }

    UAudioStream strm;
    strm.sampleRate = TONE_RATE;
    strm.channels = 2;
    strm.format = AUDIO_FMT_S16LE;
    strm.capacityFrames = 0;
    int err = uauStreamCreate(&strm);
    if (err != AUDIO_OK)
    {
        printFmtLn("beep: cannot create a stream: {0} ({1})", errorText(err), err);
        return 1;
    }
    AudioRingView ring = audioRingProducer(&strm);
    if (ring.ring is null)
    {
        printLn("beep: the kernel gave a bad stream");
        uauStreamDestroy(strm.id);
        return 1;
    }

    uint total = cast(uint)((cast(ulong)TONE_RATE * ms) / 1000);
    uint rampFrames = TONE_RATE / 200;          // 5 ms: no click at either end
    if (rampFrames * 2 > total)
        rampFrames = total / 2;
    double step = TWO_PI * cast(double)freq / TONE_RATE;
    double phase = 0.0;

    short[CHUNK_FRAMES * 2] chunk;
    uint pos = 0;
    ulong lastProgress = uticks();
    bool ok = true;

    while (pos < total)
    {
        // The server leaving ends the show
        UAudioEvent ev;
        while (uauPoll(&ev, 0) == 1)
        {
            if (ev.type == AUDIO_EV_SERVER && ev.a == 0)
                ok = false;
        }
        if (!ok)
        {
            printLn("beep: the audio server has stopped");
            break;
        }

        uint n = audioRingFree(&ring);
        if (n > CHUNK_FRAMES)
            n = CHUNK_FRAMES;
        if (n > total - pos)
            n = total - pos;
        if (n == 0)
        {
            if (uticks() - lastProgress > STALL_MS)
            {
                printLn("beep: the audio server does not respond");
                ok = false;
                break;
            }
            usleep(5);
            continue;
        }

        for (uint i = 0; i < n; i++)
        {
            uint p = pos + i;
            uint edge = p < total - p ? p : total - p;
            double amp = TONE_AMP;
            if (edge < rampFrames)
                amp = amp * cast(double)edge / cast(double)rampFrames;
            short s = cast(short)(sin(phase) * amp * 32767.0);
            chunk[2 * i] = s;
            chunk[2 * i + 1] = s;
            phase += step;
            if (phase >= TWO_PI)
                phase -= TWO_PI;
        }

        uint w = audioRingWrite(&ring, cast(const(ubyte)*)chunk.ptr, n);
        pos += w;
        if (w > 0)
        {
            uauStreamCommit(strm.id);
            lastProgress = uticks();
        }
    }

    if (ok)
    {
        // Ask the server to tell when it has played it all (it cannot know that we are done)
        UAudioEvent req;
        req.type = AUDIO_EV_REQ_DRAIN;
        if (uauSend(strm.id, &req) == AUDIO_OK)
        {
            ulong deadline = uticks() + ms + 3000;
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

    uauStreamDestroy(strm.id);
    return ok ? 0 : 1;
}
