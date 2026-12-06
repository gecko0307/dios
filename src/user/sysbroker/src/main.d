module main;

import ulib.sys.dios;
import ulib.core.file;
import ulib.core.io;
import ulib.text.str;
import ulib.sys.dios.ipc;
import ulib.sys.dios.notification;

__gshared IpcEndpoint desktopEndpoint;
__gshared uint desktopProcessId;

void handleKernelMessage(const(char)[] message)
{
    // Currently the only message from the kernel is a process exit notice
    if (message.length < IpcSysExit.sizeof)
        return;

    auto notice = cast(const(IpcSysExit)*)message.ptr;
    if (notice.type == IPC_SYS_PROCESS_EXIT)
    {
        if (notice.processId == desktopProcessId)
        {
            desktopEndpoint = 0;
            desktopProcessId = 0;
        }
    }
}

void sendReply(IpcEndpoint inbox, IpcEndpoint destination, int status)
{
    if (destination == 0)
        return;

    NotifyReply reply;
    reply.type = NOTIFY_REPLY;
    reply.status = status;
    ipcSend(inbox, destination, &reply, NotifyReply.sizeof);
}

void handleRequest(IpcEndpoint inbox, const(IpcMessageInfo)* info, const(ubyte)* request)
{
    if (info.length < uint.sizeof)
        return;

    uint type = *cast(const(uint)*)request;
    if (type == NOTIFY_REGISTER_DESKTOP)
    {
        if (info.length != NotifyRegistration.sizeof || info.sender == 0 ||
            cast(uint)utaskfind("desktop") != info.senderProcessId ||
            (cast(const(NotifyRegistration)*)request).reserved != 0)
            return;

        desktopEndpoint = info.sender;
        desktopProcessId = info.senderProcessId;
        return;
    }

    if (type == NOTIFY_MESSAGE)
    {
        NotifyHeader header;
        int status = NOTIFY_ERR_INVALID;
        if (notifyParse(request, info.length, &header))
        {
            if (desktopEndpoint == 0)
                status = NOTIFY_ERR_NO_DESKTOP;
            else
            {
                status = ipcSend(inbox, desktopEndpoint, request, info.length);
                if (status == IPC_ERR_CLOSED)
                {
                    desktopEndpoint = 0;
                    desktopProcessId = 0;
                    status = NOTIFY_ERR_NO_DESKTOP;
                }
            }
        }
        sendReply(inbox, info.sender, status);
        return;
    }

    if (info.sender == 0)
        return;
    enum reply = "Hello!";
    ipcSend(inbox, info.sender, reply.ptr, reply.length);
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

        if (info.senderProcessId == 0)
            handleKernelMessage(buffer[0 .. info.length]);
        else
            handleRequest(inbox, &info, cast(const(ubyte)*)buffer.ptr);
        // else: anonymous message from info.senderProcessId, it cannot be answered
    }
}
