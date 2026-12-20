module mixer;

import ulib.audio;

enum AUDIO_SAMPLE_RATE = 48000;
enum AUDIO_CHANNELS    = 2;
enum MIXER_MAX_CHANNELS = AUDIO_MAX_STREAMS;

struct MixerChannel
{
    UAudioStream stream;   // underlying client stream
    UAudioRing* ring;      // 
    const(short)* samples; // interleaved stereo S16LE (L, R, L, R...)
    uint totalFrames;      // length in stereo frames (samples / 2)
    uint cursorFrame;      // current playback frame
    ushort gainLeft;       // 0..256 (256 = 1.0x)
    ushort gainRight;      // 0..256 (256 = 1.0x)
    bool loop;
    bool active;
}

// Channel IDs and UAudioStream IDs are the same
__gshared MixerChannel[MIXER_MAX_CHANNELS] channels;
__gshared int[2048] accum;

/// Registers a new playback channel for a stream. The stream ring should be already mapped.
int mixerChannelSetStream(uint chid, const(UAudioStream)* strm) @nogc nothrow
{
    if (strm.id >= MIXER_MAX_CHANNELS)
        return -1;
    
    MixerChannel* ch = &channels[strm.id];
    
    ch.stream = *strm;
    ch.ring = cast(UAudioRing*)(ch.stream.ring);
    ch.samples     = cast(const(short)*)(ch.stream.ring + AUDIO_RING_DATA_OFFSET);
    ch.totalFrames = ch.stream.capacityFrames;
    ch.cursorFrame = 0;
    ch.gainLeft    = 256;
    ch.gainRight   = 256;
    ch.loop        = false;
    ch.active      = false;
    
    return strm.id;
}

UAudioStream* mixerChannelGetStream(uint chid) @nogc nothrow
{
    if (chid >= MIXER_MAX_CHANNELS)
        return null;
    
    return &channels[chid].stream;
}

/*
int mixerStreamData(uint chid)
{
    if (chid >= MIXER_MAX_CHANNELS)
        return -1;
    
    // TODO
    
    return 0;
}
*/

int mixerChannelPlay(uint chid) @nogc nothrow
{
    if (chid >= MIXER_MAX_CHANNELS)
        return -1;
    
    MixerChannel* ch = &channels[chid];
    ch.active = true;
    return 0;
}

int mixerChannelStop(uint chid) @nogc nothrow
{
    if (chid >= MIXER_MAX_CHANNELS)
        return -1;
    
    MixerChannel* ch = &channels[chid];
    ch.active = false;
    return 0;
}

/// Renders `frames` stereo frames (must be <= 1024) into `outPcm`.
void mixerRender(short* outPcm, uint frames) @nogc nothrow
{
    uint sampleCount = frames * 2;
    accum[0..sampleCount] = 0;

    foreach (ref ch; channels)
    {
        if (!ch.active)
            continue;

        uint outIdx = 0;
        while (outIdx < sampleCount && ch.active)
        {
            uint remIn  = ch.totalFrames - ch.cursorFrame;
            uint remOut = (sampleCount - outIdx) / 2;
            uint step   = remIn < remOut ? remIn : remOut;

            const(short)* src = ch.samples + ch.cursorFrame * 2;
            for (uint i = 0; i < step; i++)
            {
                accum[outIdx]     += (cast(int)src[i * 2]     * ch.gainLeft)  >> 8;
                accum[outIdx + 1] += (cast(int)src[i * 2 + 1] * ch.gainRight) >> 8;
                outIdx += 2;
            }

            ch.cursorFrame += step;
            if (ch.cursorFrame >= ch.totalFrames)
            {
                if (ch.loop)
                    ch.cursorFrame = 0;
                else
                    ch.active = false;
            }
        }
    }

    // Clamp 32-bit accumulator to 16-bit signed PCM
    for (uint i = 0; i < sampleCount; i++)
    {
        int s = accum[i];
        if (s > 32767)       s = 32767;
        else if (s < -32768) s = -32768;
        outPcm[i] = cast(short)s;
    }
}
