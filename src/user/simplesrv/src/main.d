module main;

import ulib.sys.dios;
import ulib.core.io;
import ulib.core.conv;
import ulib.time.timer;

int main(string[] args)
{
    if (uethNumDevices() == 0)
    {
        printFmtLn("simplesrv: no Ethernet controller detected");
        return 1;
    }
    
    UEthDeviceInfo ethInfo;
    if (uethDeviceInfo(0, &ethInfo) != SOC_OK)
    {
        printFmtLn("simplesrv: uethDeviceInfo failed");
        return 1;
    }
    
    if (!ethInfo.ipv4Configured)
    {
        printFmtLn("simplesrv: IPv4 is not configured");
        return 1;
    }
    
    auto ipConfig = ethInfo.ipv4;
    auto ip = ipConfig.address;
    
    int err = usocket(SOC_PROTOCOL_TCP);
    if (err < 0)
    {
        printFmtLn("simplesrv: failed to open a TCP socket (error code {0})", err);
        return 1;
    }
    int sock = err;
    
    ushort port = 80;
    err = usbind(sock, port);
    if (err < 0)
    {
        printFmtLn("simplesrv: failed to bind a socket to port {0} (error code {1})", port, err);
        return 1;
    }
    
    err = uslisten(sock, 16);
    if (err < 0)
    {
        printFmtLn("simplesrv: uslisten failed (error code {0})", err);
        return 1;
    }
    
    string response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=UTF-8\r\nContent-Length: 15\r\nConnection: close\r\n\r\nHello, world!\r\n";
    
    printFmtLn("simplesrv: listening at {0}.{1}.{2}.{3}:{4}...", ip[0], ip[1], ip[2], ip[3], port);
    while(1)
    {
        int client = usaccept(sock, null, null);
        if (client != SOC_EAGAIN)
        {
            ussend(client, response.ptr, response.length);
            usdisconnect(client);
        }
    }
    
    usclose(sock);
    
    return 0;
}
