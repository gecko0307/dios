module main;

import ulib.sys.dios;
import ulib.core.io;
import ulib.core.conv;
import ulib.time.timer;

int main(string[] args)
{
    if (args.length < 3)
    {
        printLn("Usage:");
        printLn("  tcpsend HOST PORT MESSAGE");
        return 0;
    }
    
    string hostStr = args[0];
    string portStr = args[1];
    string message = args[2];
    
    bool resolveHost = false;
    UIPv4Addr ip = [0, 0, 0, 0];
    if (!parseIpv4(hostStr, ip))
        resolveHost = true;
    
    int port = 0;
    if (!parseInt(portStr, port) || port < 0)
    {
        printFmtLn("tcpsend: illegal port \"{0}\"", portStr);
        return 1;
    }
    
    if (port > SOC_MAX_PORT)
    {
        printFmtLn("tcpsend: port number cannot be larger than {0}", SOC_MAX_PORT);
        return 1;
    }
    
    int err = 0;
    
    if (resolveHost)
    {
        UDnsResult dnsResult;
        err = udnsResolve(hostStr.ptr, hostStr.length, &dnsResult);
        if (err < 0)
        {
            printFmtLn("tcpsend: failed to resolve \"{0}\" (error code {1})", hostStr, err);
            return 1;
        }
        
        ip = dnsResult.ipv4;
        
        if (dnsResult.ttl == 0)
        {
            printFmtLn("tcpsend: TTL for \"{0}\" is zero", hostStr);
            return 1;
        }
    }
    
    err = usocket(SOC_PROTOCOL_TCP);
    if (err < 0)
    {
        printFmtLn("tcpsend: failed to open a TCP socket (error code {0})", err);
        return 1;
    }
    int sock = err;
    
    printFmtLn("tcpsend: connecting to {0}.{1}.{2}.{3}:{4}...", ip[0], ip[1], ip[2], ip[3], port);
    err = usconnect(sock, ip, cast(ushort)port);
    if (err != SOC_EINPROGRESS)
    {
        printFmtLn("tcpsend: usconnect failed (error code {0})", err);
        return 1;
    }
    
    auto pollEntry = UPollEntry(sock, SOC_POLLOUT);
    int numEntries = uspoll(&pollEntry, 1, 5000);
    if (numEntries == 0)
    {
        printFmtLn("tcpsend: uspoll failed ({0})", pollEntry.revents);
        return 1;
    }
    
    printFmtLn("tcpsend: sending data...");
    err = ussend(sock, message.ptr, message.length);
    if (err < 0)
    {
        printFmtLn("tcpsend: sending failed (error code {0})", err);
        return 1;
    }
    
    printLn("tcpsend: waiting for a response...");
    ubyte[1024] buf;
    Stopwatch sw;
    sw.start();
    while(1)
    {
        UIPv4Addr srcIp;
        ushort srcPort;
        long numBytes = usrecvfrom(sock, buf.ptr, buf.length, &srcIp, &srcPort);
        if (numBytes > 0)
        {
            printFmtLn("tcpsend: received {0} octet(s): \"{1}\"", numBytes, cast(string)buf[0..numBytes]);
            break;
        }
        else
        {
            if (sw.elapsed.seconds >= 10.0)
            {
                sw.stop();
                printLn("tcpsend: timeout (10s)");
                break;
            }
        }
    }
    
    usclose(sock);
    
    return 0;
}
