module main;

import ulib.sys.dios;
import ulib.core.io;
import ulib.core.conv;
import ulib.time.timer;

/// Parses an IPv4 address (X.X.X.X).
/// Returns the pointer after it, or null.
const(char)* parseIp(const(char)* s, ubyte* ip) @nogc nothrow
{
    while (*s == ' ' || *s == '\t')
        s++;
    foreach (i; 0..4)
    {
        if (*s < '0' || *s > '9')
            return null;
        uint v = 0;
        uint digits = 0;
        while (*s >= '0' && *s <= '9')
        {
            v = v * 10 + (*s - '0');
            if (++digits > 3 || v > 255)
                return null;
            s++;
        }
        ip[i] = cast(ubyte)v;
        if (i < 3)
        {
            if (*s != '.')
                return null;
            s++;
        }
    }
    return s;
}

int main(string[] args)
{
    if (args.length < 3)
    {
        printLn("Usage:");
        printLn("  udpsend HOST PORT MESSAGE");
        return 0;
    }
    
    string hostStr = args[0];
    string portStr = args[1];
    string message = args[2];
    
    bool resolveHost = false;
    UIPv4Addr ip = [0, 0, 0, 0];
    if (parseIp(hostStr.ptr, ip.ptr) is null)
        resolveHost = true;
    
    int port = 0;
    if (!parseInt(portStr, port) || port < 0)
    {
        printFmtLn("udpsend: illegal port \"{0}\"", portStr);
        return 1;
    }
    
    if (port > SOC_MAX_PORT)
    {
        printFmtLn("udpsend: port number cannot be larger than {0}", SOC_MAX_PORT);
        return 1;
    }
    
    if (message.length > UDP_MAX_DGRAM)
    {
        printFmtLn("udpsend: message too long ({0} octets); UDP allows {1} octets maximum", message.length, UDP_MAX_DGRAM);
        return 1;
    }
    
    int err = 0;
    
    if (resolveHost)
    {
        UDnsResult dnsResult;
        err = udnsResolve(hostStr.ptr, hostStr.length, &dnsResult);
        if (err < 0)
        {
            printFmtLn("udpsend: failed to resolve \"{0}\" (error code {1})", hostStr, err);
            return 1;
        }
        
        ip = dnsResult.ipv4;
        
        if (dnsResult.ttl == 0)
        {
            printFmtLn("udpsend: TTL for \"{0}\" is zero", hostStr);
            return 1;
        }
    }
    
    err = usocket(SOC_PROTOCOL_UDP);
    if (err < 0)
    {
        printFmtLn("Failed to open a UDP socket (error code {0})", err);
        return 1;
    }
    int sock = err;
    
    printFmtLn("Sending data to {0}.{1}.{2}.{3}:{4}...", ip[0], ip[1], ip[2], ip[3], port);
    err = ussendto(sock, ip, cast(ushort)port, message.ptr, message.length);
    if (err < 0)
    {
        printFmtLn("Sending failed (error code {0})", err);
        return 1;
    }
    
    printLn("Waiting for a response...");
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
            printFmtLn("Received {0} octet(s): \"{1}\"", numBytes, cast(string)buf[0..numBytes]);
            break;
        }
        else
        {
            if (sw.elapsed.seconds >= 10.0)
            {
                sw.stop();
                printLn("Timeout (10s)");
                break;
            }
        }
    }
    
    usclose(sock);
    
    return 0;
}
