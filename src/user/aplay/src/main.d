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
module main;

import ulib.core.io;
import ulib.core.conv;
import ulib.core.file;
import ulib.sys.dios;
import ulib.audio;
import formats.mp3 : MINIMP3_MAX_SAMPLES_PER_FRAME;
import stream;
import dec_wav;
import dec_mp3;

enum uint PAUSE_MS  = 5;
enum ulong STALL_MS = 3000;

// Add future formats (e.g. FLAC_DECODER, OGG_DECODER) right here
immutable Decoder[] DECODERS = [
    WAV_DECODER,
    MP3_DECODER,
];

__gshared short[MINIMP3_MAX_SAMPLES_PER_FRAME] pcmBuf;

private void printTime(ulong seconds)
{
    printFmt("{0}:", cast(uint)(seconds / 60));
    uint s = cast(uint)(seconds % 60);
    if (s < 10)
        printStr("0");
    printFmt("{0}", s);
}

private const(Decoder)* detectDecoder(ref StreamReader sr)
{
    const(ubyte)* head;
    size_t len = sr.peek(&head, PROBE_MAX_BYTES);
    if (len == 0)
        return null;

    foreach (ref dec; DECODERS)
    {
        if (dec.probe(head, len))
            return &dec;
    }
    return null;
}

private int play(string path, int volume)
{
    auto opened = File.open(path, FileAccessMode.Read);
    if (!opened.success)
    {
        printFmtLn("aplay: cannot open {0}", path);
        return 1;
    }

    StreamReader sr;
    sr.init(opened.value);

    const(Decoder)* dec = detectDecoder(sr);
    if (dec is null)
    {
        printFmtLn("aplay: {0}: unrecognized audio format", path);
        sr.file.close();
        return 1;
    }

    TrackInfo info;
    string err = dec.open(sr, info);
    if (err !is null)
    {
        printFmtLn("aplay: {0}: {1}", path, err);
        sr.file.close();
        return 1;
    }

    UAudioStream strm;
    strm.sampleRate = info.sampleRate;
    strm.channels = cast(ubyte)info.channels;
    strm.format = AUDIO_FMT_S16LE;
    strm.capacityFrames = info.sampleRate / 2;

    int rc = uauStreamCreate(&strm);
    if (rc != AUDIO_OK)
    {
        if (rc == AUDIO_ENOSERVER)
            printLn("aplay: no audio server is running (start it with `audio start`)");
        else
            printFmtLn("aplay: cannot create a stream (error code {0})", rc);
        sr.file.close();
        return 1;
    }

    AudioRingView ring = audioRingProducer(&strm);
    if (ring.ring is null)
    {
        printLn("aplay: the kernel gave a bad stream");
        uauStreamDestroy(strm.id);
        sr.file.close();
        return 1;
    }

    printFmt("{0}: [{1}] {2} Hz, {3} ch", path, dec.name, info.sampleRate, info.channels);
    if (info.formatDesc.length > 0)
        printFmt(", {0}", info.formatDesc);
    if (info.durationSec != ulong.max)
    {
        printStr(", ");
        printTime(info.durationSec);
    }
    printStr("\n");

    if (volume >= 0)
    {
        UAudioEvent req;
        req.type = AUDIO_EV_REQ_VOLUME;
        req.a = volume;
        uauSend(strm.id, &req);
    }

    bool ok = true;
    bool serverLost = false;
    ulong lastProgress = uticks();

    while (ok)
    {
        int frames = dec.decode(sr, pcmBuf[], err);
        if (frames < 0)
        {
            printFmtLn("aplay: {0}: {1}", path, err);
            ok = false;
            break;
        }
        if (frames == 0)
            break;

        uint done = 0;
        uint uframes = cast(uint)frames;
        while (done < uframes)
        {
            uint room = audioRingFree(&ring);
            if (room == 0)
            {
                if (uticks() - lastProgress > STALL_MS)
                {
                    printLn("aplay: the audio server does not respond");
                    ok = false;
                    break;
                }
                UAudioEvent ev;
                int got = uauPoll(&ev, PAUSE_MS);
                if (got < 0 || (got == 1 && ev.type == AUDIO_EV_SERVER && ev.a == 0))
                {
                    printLn("aplay: the audio server has stopped");
                    serverLost = true;
                    ok = false;
                    break;
                }
                continue;
            }

            uint n = uframes - done;
            if (n > room)
                n = room;
            uint w = audioRingWrite(&ring, cast(const(ubyte)*)(pcmBuf.ptr + cast(size_t)done * info.channels), n);
            done += w;
            if (w > 0)
            {
                uauStreamCommit(strm.id);
                lastProgress = uticks();
            }
        }
    }
    sr.file.close();

    if (ok)
    {
        UAudioEvent req;
        req.type = AUDIO_EV_REQ_DRAIN;
        if (uauSend(strm.id, &req) == AUDIO_OK)
        {
            ulong deadline = uticks() + 3000;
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
    printLn("Usage: aplay [-v PERCENT] FILE...");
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
