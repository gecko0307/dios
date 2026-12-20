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
 * The mixer of the audio server.
 *
 * Every client stream is a ring of frames (any rate from 8 to 192 kHz, mono or stereo, S16LE) that the client
 * fills and this module drains. mixerRender() produces the device's format (stereo S16LE at `mixerOutRate`):
 * each stream is resampled (linear interpolation), scaled by its gain, added into a 32-bit accumulator and
 * clamped. Streams do not have a "length": a stream plays whatever is in its ring and stays silent while it is
 * empty. Clients tell the end of a sound by AUDIO_EV_REQ_DRAIN (see mixerChannelDrain).
 */
module mixer;

import ulib.audio;

enum MIXER_MAX_CHANNELS = AUDIO_MAX_STREAMS;
enum MIXER_CHUNK_FRAMES = 512;          // the most mixerRender() makes at a time
enum MIXER_UNDERRUN_EVENT_MS = 1000;    // at most one AUDIO_EV_UNDERRUN per stream per this time
enum ushort MIXER_UNITY_GAIN = 256;

struct MixerChannel
{
    bool used;
    uint id;                // the kernel's stream ID (they grow forever, so they are not channel indices)
    AudioRingView ring;     // our own position in the client's ring
    uint step;              // source frames per output frame, 16.16
    // Resampler: `cur` is the source frame the output position is at (or past, by `frac`), `nxt` the one after it.
    // `have` says how many of them are valid; `adv` is how many whole source frames the position still has to
    // move over (they may not have arrived yet).
    int curL, curR, nxtL, nxtR;
    uint have;
    uint frac;              // 16.16, between cur and nxt
    uint adv;
    ushort gainLeft;        // 0..256 (256 = 1.0x)
    ushort gainRight;
    ubyte volume;           // percent, what the client asked for
    bool running;           // produced sound and has not run dry since
    bool dryEvent;          // ran dry: tell the client (mixerService)
    uint lastDryEventMs;
    bool drainPending;      // the client wants AUDIO_EV_DRAINED
    bool drainMarked;       // ... and the ring is empty; waiting for the device to play what it has been given
    ulong drainMark;        // device frames written when the ring got empty
}

__gshared MixerChannel[MIXER_MAX_CHANNELS] channels;
__gshared int[MIXER_CHUNK_FRAMES * 2] accum;
__gshared uint mixerOutRate = 48000;

/// Sets the rate of the device the mixer renders for.
void mixerInit(uint outRate) @nogc nothrow
{
    mixerOutRate = outRate;
    foreach (ref ch; channels)
        ch = MixerChannel.init;
}

private MixerChannel* mixerFind(uint id) @nogc nothrow
{
    foreach (ref ch; channels)
        if (ch.used && ch.id == id)
            return &ch;
    return null;
}

private ushort percentToGain(uint percent) @nogc nothrow
{
    if (percent > 100)
        percent = 100;
    return cast(ushort)((percent * MIXER_UNITY_GAIN + 50) / 100);
}

/// Registers a stream the server has just mapped (`strm` as uauServerMap filled it).
/// Returns the channel index, or -1 if the stream is not usable or there is no room (the caller should unmap it).
int mixerChannelSetStream(uint id, const(UAudioStream)* strm) @nogc nothrow
{
    if (strm.sampleRate < AUDIO_STREAM_MIN_RATE || strm.sampleRate > AUDIO_STREAM_MAX_RATE)
        return -1;
    AudioRingView view = audioRingConsumer(strm);
    if (view.ring is null)
        return -1;

    // The same ID again (the server was restarted): start over in the same slot
    MixerChannel* ch = mixerFind(id);
    if (ch is null)
    {
        foreach (ref c; channels)
        {
            if (!c.used)
            {
                ch = &c;
                break;
            }
        }
    }
    if (ch is null)
        return -1;

    *ch = MixerChannel.init;
    ch.used = true;
    ch.id = id;
    ch.ring = view;
    ch.step = cast(uint)((cast(ulong)strm.sampleRate << 16) / mixerOutRate);
    ch.gainLeft = MIXER_UNITY_GAIN;
    ch.gainRight = MIXER_UNITY_GAIN;
    ch.volume = 100;
    return cast(int)(ch - channels.ptr);
}

/// Forgets a stream. Call it BEFORE uauServerUnmap: the ring must not be touched afterwards.
bool mixerChannelRemove(uint id) @nogc nothrow
{
    MixerChannel* ch = mixerFind(id);
    if (ch is null)
        return false;
    *ch = MixerChannel.init;
    return true;
}

/// Sets the stream's volume (0..100, more is cut to 100). Returns what was set, or -1 if there is no such stream.
int mixerChannelSetVolume(uint id, int percent) @nogc nothrow
{
    MixerChannel* ch = mixerFind(id);
    if (ch is null)
        return -1;
    if (percent < 0)
        percent = 0;
    if (percent > 100)
        percent = 100;
    ch.volume = cast(ubyte)percent;
    ch.gainLeft = percentToGain(percent);
    ch.gainRight = ch.gainLeft;
    return percent;
}

/// The client wants to hear (AUDIO_EV_DRAINED) when everything it has put in the ring has been played.
bool mixerChannelDrain(uint id) @nogc nothrow
{
    MixerChannel* ch = mixerFind(id);
    if (ch is null)
        return false;
    ch.drainPending = true;
    ch.drainMarked = false;
    return true;
}

/// Is somebody waiting for AUDIO_EV_DRAINED?
bool mixerDraining() @nogc nothrow
{
    foreach (ref ch; channels)
        if (ch.used && ch.drainPending)
            return true;
    return false;
}

// Takes the next frame of the ring (into nxt if cur is there already)
private bool chLoad(MixerChannel* ch) @nogc nothrow
{
    int l, r;
    if (!audioRingTake(&ch.ring, &l, &r))
        return false;
    if (ch.have == 0)
    {
        ch.curL = l;
        ch.curR = r;
    }
    else
    {
        ch.nxtL = l;
        ch.nxtR = r;
    }
    ch.have++;
    return true;
}

// Brings the resampler to a state where the next output frame can be made: the position is moved over the
// frames it has passed, cur (and nxt, if between them) is loaded. False if the ring does not have enough.
private bool chEnsure(MixerChannel* ch) @nogc nothrow
{
    while (ch.adv > 0)
    {
        if (ch.have > 0)
        {
            ch.curL = ch.nxtL;
            ch.curR = ch.nxtR;
            ch.have--;
            ch.adv--;
        }
        else
        {
            int l, r;
            if (!audioRingTake(&ch.ring, &l, &r))
                return false;
            ch.adv--;           // skipped (the output rate is lower than the stream's)
        }
    }
    while (ch.have < 2 && chLoad(ch)) {}
    if (ch.have == 0)
        return false;
    if (ch.frac != 0 && ch.have < 2)
        return false;
    return true;
}

// Mixes up to `frames` frames of one channel into accum. Returns how many it made.
private uint chRender(MixerChannel* ch, uint frames) @nogc nothrow
{
    uint n = 0;
    while (n < frames)
    {
        if (!chEnsure(ch))
            break;

        int l = ch.curL;
        int r = ch.curR;
        if (ch.frac != 0)       // between cur and nxt
        {
            l += cast(int)((cast(long)(ch.nxtL - l) * ch.frac) >> 16);
            r += cast(int)((cast(long)(ch.nxtR - r) * ch.frac) >> 16);
        }
        accum[n * 2]     += (l * ch.gainLeft)  >> 8;
        accum[n * 2 + 1] += (r * ch.gainRight) >> 8;
        n++;

        uint f = ch.frac + ch.step;
        ch.adv += f >> 16;
        ch.frac = f & 0xFFFF;
    }
    audioRingPublish(&ch.ring);

    if (n > 0)
        ch.running = true;
    if (n < frames && ch.running)
    {
        // The ring emptied in the middle of the sound. If the client said it was finishing, that is no fault
        ch.running = false;
        if (!ch.drainPending)
        {
            audioRingCountUnderrun(&ch.ring);
            ch.dryEvent = true;
        }
    }
    return n;
}

/**
 * Renders at most `frames` (and not more than MIXER_CHUNK_FRAMES) stereo frames into `outPcm`.
 * Returns how many frames it made: that is as many as the longest-running stream had, not more, so nothing is
 * padded with silence (the caller writes just that much). 0 means that all the rings are empty.
 */
uint mixerRender(short* outPcm, uint frames) @nogc nothrow
{
    if (frames > MIXER_CHUNK_FRAMES)
        frames = MIXER_CHUNK_FRAMES;
    uint sampleCount = frames * 2;
    for (uint i = 0; i < sampleCount; i++)
        accum[i] = 0;

    uint produced = 0;
    foreach (ref ch; channels)
    {
        if (!ch.used)
            continue;
        uint n = chRender(&ch, frames);
        if (n > produced)
            produced = n;
    }

    // Clamp the 32-bit accumulator to 16-bit signed PCM
    for (uint i = 0; i < produced * 2; i++)
    {
        int s = accum[i];
        if (s > 32767)       s = 32767;
        else if (s < -32768) s = -32768;
        outPcm[i] = cast(short)s;
    }
    return produced;
}

/**
 * Housekeeping after rendering: tells clients about it (AUDIO_EV_UNDERRUN, AUDIO_EV_DRAINED).
 * `written`: frames given to the device since the server started; `queued`: of them, how many it has not
 * played yet; `nowMs`: the time.
 */
void mixerService(ulong written, uint queued, uint nowMs) @nogc nothrow
{
    ulong played = written - queued;
    foreach (ref ch; channels)
    {
        if (!ch.used)
            continue;

        if (ch.dryEvent)
        {
            ch.dryEvent = false;
            if (nowMs - ch.lastDryEventMs >= MIXER_UNDERRUN_EVENT_MS || ch.lastDryEventMs == 0)
            {
                ch.lastDryEventMs = nowMs | 1;  // never 0: that means "no event yet"
                UAudioEvent ev;
                ev.type = AUDIO_EV_UNDERRUN;
                ev.stream = ch.id;
                ev.a = cast(int)ch.ring.ring.underruns;
                uauSend(ch.id, &ev);
            }
        }

        if (ch.drainPending)
        {
            bool more = chEnsure(&ch);     // anything left to play (or newly written)?
            audioRingPublish(&ch.ring);
            if (more)
            {
                ch.drainMarked = false;
            }
            else
            {
                if (!ch.drainMarked)
                {
                    ch.drainMarked = true;
                    ch.drainMark = written;     // the last of the stream's sound is within this
                }
                if (played >= ch.drainMark)
                {
                    ch.drainPending = false;
                    ch.drainMarked = false;
                    UAudioEvent ev;
                    ev.type = AUDIO_EV_DRAINED;
                    ev.stream = ch.id;
                    uauSend(ch.id, &ev);
                }
            }
        }
    }
}
