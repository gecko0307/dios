module main;

import ulib.sys.dios;
import ulib.core.file;
import ulib.core.io;
import ulib.text.str;
import ulib.sys.dios.ipc;

// Simple IPC broker that sends "Hello!" in response to all messages

void handleKernelMessage(const(char)[] message)
{
    // Currently the only message from the kernel is a process exit notice
    if (message.length < IpcSysExit.sizeof)
        return;

    auto notice = cast(const(IpcSysExit)*)message.ptr;
    if (notice.type == IPC_SYS_PROCESS_EXIT)
    {
        // notice.processId has exited
    }
}

void handleRequest(IpcEndpoint inbox, IpcEndpoint from, const(char)[] request)
{
    if (request.length == 0)
        return;

    //printLn(request);

    enum reply = "Hello!";
    
    // The client may have exited or its inbox may be full: nothing to do about it
    ipcSend(inbox, from, reply.ptr, reply.length);
}

int main(string[] args)
{
    long started = ipcBrokerBegin();
    if (started < 0)
    {
        printLn(started == IPC_ERR_EXISTS?
            "A system broker instance is already running!" :
            "Cannot start the broker");
        return 1;
    }
    IpcEndpoint inbox = cast(IpcEndpoint)started;

    align(8) char[IPC_MAX_MESSAGE_SIZE] buffer; // aligned so that IpcSysExit can be read in place

    printLn("Waiting for messages...");
    while (true)
    {
        IpcMessageInfo info;
        int r = ipcReceive(inbox, buffer.ptr, buffer.length, &info, -1);
        if (r < 0)
        {
            // Cannot recover: retrying would fail the same way
            printLn("Receive failed, stopping");
            return 1;
        }
        if (r == 0)
            continue;

        const(char)[] message = buffer[0 .. info.length];

        if (info.senderProcessId == 0)
            handleKernelMessage(message);
        else if (info.sender != 0)
            handleRequest(inbox, info.sender, message);
        // else: anonymous message from info.senderProcessId, it cannot be answered
    }
}
