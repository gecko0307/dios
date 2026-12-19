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
    if (!parseInt(portStr, port) || port < 1) // port 0 is not a valid destination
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
        usclose(sock);
        return 1;
    }

    // POLLOUT also fires when the connect FAILED (together with POLLERR/POLLHUP), so a ready
    // socket is not yet a connected one: ask for the state and the pending error.
    auto pollEntry = UPollEntry(sock, SOC_POLLOUT);
    if (uspoll(&pollEntry, 1, 5000) == 0)
    {
        printLn("tcpsend: connection timed out (5s)");
        usclose(sock);
        return 1;
    }

    USocketInfo info;
    err = usinfo(sock, &info);
    if (err < 0 || info.error < 0 || info.state != SOC_ST_CONNECTED)
    {
        printFmtLn("tcpsend: connection failed (error code {0})", err < 0 ? err : info.error);
        usclose(sock);
        return 1;
    }

    printLn("tcpsend: sending data...");
    // A TCP send may take fewer bytes than offered (or none, if the buffer is full): loop.
    size_t sent = 0;
    Stopwatch sendTimer;
    sendTimer.start();
    while (sent < message.length)
    {
        long n = ussend(sock, message.ptr + sent, message.length - sent);
        if (n > 0)
        {
            sent += n;
            continue;
        }
        if (n != SOC_EAGAIN)
        {
            printFmtLn("tcpsend: sending failed (error code {0})", n);
            usclose(sock);
            return 1;
        }
        if (sendTimer.elapsed.seconds >= 10.0)
        {
            printLn("tcpsend: timeout while sending (10s)");
            usclose(sock);
            return 1;
        }
        pollEntry = UPollEntry(sock, SOC_POLLOUT);
        uspoll(&pollEntry, 1, 1000);
    }

    // TCP is a stream: the reply may arrive in pieces, so collect it until we have as much as we
    // sent (an echo), the peer closes (recv returns 0), or 10 seconds are over.
    printLn("tcpsend: waiting for a response...");
    ubyte[1024] buf;
    size_t received = 0;
    bool timedOut = false;
    bool closedByPeer = false;
    bool failed = false;
    Stopwatch sw;
    sw.start();
    while (received < sent)
    {
        double left = 10.0 - sw.elapsed.seconds;
        if (left <= 0.0)
        {
            timedOut = true;
            break;
        }

        // sleep in the kernel instead of spinning on EAGAIN
        pollEntry = UPollEntry(sock, SOC_POLLIN);
        if (uspoll(&pollEntry, 1, cast(int)(left * 1000.0) + 1) == 0)
        {
            timedOut = true;
            break;
        }

        long n = usrecvfrom(sock, buf.ptr, buf.length, null, null);
        if (n > 0)
        {
            printFmtLn("tcpsend: received {0} octet(s): \"{1}\"", n, cast(string)buf[0 .. n]);
            received += n;
        }
        else if (n == 0)
        {
            closedByPeer = true; // end of stream
            break;
        }
        else if (n != SOC_EAGAIN)
        {
            printFmtLn("tcpsend: receiving failed (error code {0})", n);
            failed = true;
            break;
        }
    }

    if (timedOut)
        printFmtLn("tcpsend: timeout (10s), received {0} of {1} octet(s)", received, sent);
    else if (closedByPeer)
        printFmtLn("tcpsend: connection closed by the peer, received {0} octet(s)", received);

    usclose(sock);

    return (timedOut || failed) ? 1 : 0;
}
