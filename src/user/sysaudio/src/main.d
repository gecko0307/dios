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
import ulib.sys.dios;
import ulib.audio;
import mixer;

__gshared bool running = true;

void handleEvent(const(UAudioEvent)* ev)
{
    switch (ev.type)
    {
        case AUDIO_EV_STREAM_NEW:
            UAudioStream strm;
            strm.id = ev.stream;
            if (uauServerMap(&strm) != AUDIO_OK)
            {
                // TODO
                break;
            }
            int chid = mixerChannelSetStream(strm.id, &strm);
            if (chid == -1)
            {
                // TODO
            }
            break;

        case AUDIO_EV_STREAM_DATA:
            mixerChannelPlay(ev.stream);
            break;

        case AUDIO_EV_STREAM_GONE:
            uint chid = ev.stream;
            mixerChannelStop(chid);
            UAudioStream* strm = mixerChannelGetStream(chid);
            if (strm is null)
                break;
            if (uauServerUnmap(strm.id) != AUDIO_OK)
            {
                // TODO
                break;
            }
            break;
        
        case AUDIO_EV_REQ_DRAIN:
            // TODO
            break;
        
        case AUDIO_EV_REQ_VOLUME:
            // TODO
            break;

        default:
            break;
    }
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
    if (numDevices == 0)
    {
        printLn("sysaudio: no audio devices detected");
        return 1;
    }
    
    // TODO: config for device selection
    int err = uauServerBegin(0);
    if (err != AUDIO_OK)
    {
        printFmtLn("sysaudio: uauServerBegin failed (error code {0})", err);
        return 1;
    }
    
    while (running)
    {
        long timeout = -1;
        
        UAudioEvent ev;
        int got = uauPoll(&ev, timeout);
        while (got == 1)
        {
            handleEvent(&ev);
            got = uauPoll(&ev, 0); // everything that is already waiting
        }
        if (got < 0)
            break; // not the server any more
    }
    
    return 0;
}
