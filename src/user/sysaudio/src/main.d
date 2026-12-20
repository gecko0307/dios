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
 * sysaudio: the audio server.
 *
 * Owns the sound device (uauServerBegin) and mixes the streams of all the programs that use it. A client makes a
 * stream (uauStreamCreate), writes frames into its shared ring and commits them (uauStreamCommit). The kernel
 * tells us about it with events; the sound itself is read straight from the rings (see mixer.d).
 *
 * The loop keeps a short queue of mixed sound (SYSAUDIO_TARGET_MS) in the device. While there is sound to play
 * we wake up every SYSAUDIO_TICK_MS to top it up; otherwise we sleep until the kernel has an event for us.
 */
module main;

import ulib.core.io;
import ulib.sys.dios;
import ulib.audio;
import mixer;

enum SYSAUDIO_TARGET_MS = 60;   // how much sound is kept in the device's queue (the latency)
enum SYSAUDIO_TICK_MS   = 10;   // how often the queue is topped up
enum SYSAUDIO_MIN_FRAMES = 128; // no writes smaller than this (unless the queue is nearly full)

__gshared bool running = true;
__gshared int device = 0;
__gshared uint outRate = 48000;
__gshared uint ringBytes = 0;       // the device's queue
__gshared ulong framesWritten = 0;
__gshared short[MIXER_CHUNK_FRAMES * 2] pcm;

void handleEvent(const(UAudioEvent)* ev)
{
    switch (ev.type)
    {
        case AUDIO_EV_STREAM_NEW:
        {
            UAudioStream strm;
            strm.id = ev.stream;
            if (uauServerMap(&strm) != AUDIO_OK)
                break;                  // nothing is mapped; the client will not be heard
            if (mixerChannelSetStream(strm.id, &strm) < 0)
                uauServerUnmap(strm.id);    // not a usable stream, or too many of them
            break;
        }

        case AUDIO_EV_STREAM_DATA:
            // Nothing to do: the loop reads the rings anyway. This event is what wakes us up from sleeping
            break;

        case AUDIO_EV_STREAM_GONE:
            // Forget it first: the ring is not ours any more once it is unmapped
            mixerChannelRemove(ev.stream);
            uauServerUnmap(ev.stream);
            break;

        case AUDIO_EV_REQ_DRAIN:
            mixerChannelDrain(ev.stream);
            break;

        case AUDIO_EV_REQ_VOLUME:
        {
            int applied = mixerChannelSetVolume(ev.stream, ev.a);
            if (applied >= 0)
            {
                UAudioEvent reply;
                reply.type = AUDIO_EV_VOLUME;
                reply.stream = ev.stream;
                reply.a = applied;
                uauSend(ev.stream, &reply);
            }
            break;
        }

        default:
            break;
    }
}

// Tops the device's queue up with mixed sound. Returns true if we have to come back soon.
bool pump()
{
    int writable = uauWritable(device);
    if (writable < 0)
    {
        printFmtLn("sysaudio: uauWritable failed (error code {0})", writable);
        running = false;
        return false;
    }

    uint free = cast(uint)writable;
    if (free > ringBytes)
        free = ringBytes;
    uint fill = (ringBytes - free) / 4;                 // frames waiting to be played
    uint target = outRate / 1000 * SYSAUDIO_TARGET_MS;

    bool wrote = false;
    while (fill < target)
    {
        uint want = target - fill;
        if (want < SYSAUDIO_MIN_FRAMES)
            break;
        if (want > MIXER_CHUNK_FRAMES)
            want = MIXER_CHUNK_FRAMES;
        if (want * 4 > free)
            break;

        uint n = mixerRender(pcm.ptr, want);
        if (n == 0)
            break;                                      // every stream is silent

        int w = uauWrite(device, pcm.ptr, n * 4);
        if (w < 0)
        {
            printFmtLn("sysaudio: uauWrite failed (error code {0})", w);
            break;
        }
        uint wf = cast(uint)w / 4;
        framesWritten += wf;
        fill += wf;
        free -= cast(uint)w;
        wrote = true;
        if (wf < n)
            break;
    }

    mixerService(framesWritten, fill, cast(uint)uticks());
    return wrote || fill > 0 || mixerDraining();
}

int main(string[] args)
{
    // Check privilege level
    if (uprivGet() < PRIV_SERVER)
    {
        if (uprivWait(PRIV_SERVER, -1) != 1)
        {
            printFmtLn("sysaudio: permission denied. Run with privilege level 1");
            return 1;
        }
    }

    int numDevices = uauDeviceCount();
    if (numDevices <= 0)
    {
        printLn("sysaudio: no audio devices detected");
        return 1;
    }

    // TODO: config for device selection
    device = 0;
    int err = uauServerBegin(device);
    if (err != AUDIO_OK)
    {
        printFmtLn("sysaudio: uauServerBegin failed (error code {0})", err);
        return 1;
    }

    // The mixer makes what the device plays
    UAudioServerInfo info;
    UAudioDeviceInfo devInfo;
    if (uauServerInfo(&info) != AUDIO_OK || uauDeviceInfo(device, &devInfo) != AUDIO_OK)
    {
        printLn("sysaudio: cannot get device info");
        uauServerEnd();
        return 1;
    }
    if (info.channels != 2 || info.bits != 16 || info.sampleRate < AUDIO_STREAM_MIN_RATE ||
        info.sampleRate > AUDIO_STREAM_MAX_RATE || devInfo.ringBytes < 4096)
    {
        printFmtLn("sysaudio: unsupported device format ({0} Hz, {1} channels, {2} bits)",
            info.sampleRate, cast(uint)info.channels, cast(uint)info.bits);
        uauServerEnd();
        return 1;
    }
    outRate = info.sampleRate;
    ringBytes = devInfo.ringBytes;
    mixerInit(outRate);

    bool busy = false;
    while (running)
    {
        // Sleep until the kernel has something for us, but wake up in time to keep the device fed while sound plays
        long timeout = busy ? SYSAUDIO_TICK_MS : -1;

        UAudioEvent ev;
        int got = uauPoll(&ev, timeout);
        while (got == 1)
        {
            handleEvent(&ev);
            got = uauPoll(&ev, 0); // everything that is already waiting
        }
        if (got < 0)
            break; // not the server any more

        busy = pump();
    }

    uauServerEnd();
    return 0;
}
