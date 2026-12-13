module main;

import ulib.sys.dios;
import ulib.core.file;
import ulib.core.io;
import ulib.text.str;
import ulib.sys.dios.ipc;
import ulib.sys.dios.notification;
import ulib.sys.dios.powerctl;

__gshared IpcEndpoint desktopEndpoint;
__gshared uint desktopProcessId;

bool shutdown()
{
    // TODO: stop all processes first
    
    //printLn("Shutting down the computer...");
    int err = ushutdown(0);
    switch(err)
    {
        case ADMIN_OK:
            break;
        case ADMIN_EINVAL:
            //printLn("shutdown: invalid argument");
            return false;
        case ADMIN_EPERM:
            //printLn("shutdown: permission denied");
            return false;
        case ADMIN_EHWD:
            //printLn("shutdown: hardware error");
            return false;
        default:
            //printLn("shutdown: unknown error");
            return false;
    }
    return true;
}

bool reboot()
{
    // TODO: stop all processes first
    
    //printLn("Rebooting...");
    int err = ureboot(0);
    switch(err)
    {
        case ADMIN_OK:
            break;
        case ADMIN_EINVAL:
            //printLn("reboot: invalid argument");
            return false;
        case ADMIN_EPERM:
            //printLn("reboot: permission denied");
            return false;
        case ADMIN_EHWD:
            //printLn("reboot: hardware error");
            return false;
        default:
            //printLn("reboot: unknown error");
            return false;
    }
    return true;
}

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
    
    uint mtype = *cast(const(uint)*)request;
    switch (mtype)
    {
        case MTYPE_NOTIFICATION:
            handleNotification(inbox, info, request);
            break;
        case MTYPE_POWERCTL:
            handlePowerControl(inbox, info, request);
            break;
        default:
            break;
    }
}

void handlePowerControl(IpcEndpoint inbox, const(IpcMessageInfo)* info, const(ubyte)* request)
{
    if (info.length < PowerCtlHeader.sizeof)
        return;
    
    PowerCtlHeader header = *cast(PowerCtlHeader*)request;
    switch (header.action)
    {
        case ACTION_PC_SHUTDOWN:
            shutdown();
            break;
        case ACTION_PC_REBOOT:
            reboot();
            break;
        default:
            break;
    }
}

void handleNotification(IpcEndpoint inbox, const(IpcMessageInfo)* info, const(ubyte)* request)
{
    if (info.length < uint.sizeof * 2) // 8 bytes minimum: mtype + type
        return;

    uint type = *cast(const(uint)*)(request + uint.sizeof);
    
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
        if (notifyMessageParse(request, info.length, &header))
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
    if (uprivGet() < PRIV_SERVER)
    {
        printLn("System broker requires server privilege level (1)");
        return 1;
    }
    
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
