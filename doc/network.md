# Network

DIOS kernel provides a basic Ethernet networking stack, including IPv4, DNS, UDP and TCP protocols. The user-side interface for it is largely inspired by Berkeley sockets, though it does not replicate them exactly.

## `ussendto` vs `ussend`

The `ussendto` function is typically used for UDP sockets. Since the UDP protocol is connectionless, this function allows you to specify the IP address and port to which data should be sent. In the case of TCP sockets, the IP address and port parameters are ignored, and the function behaves in the same way as `ussend`.

The `ussend` function is generally used for TCP sockets that have an established connection. Before using it, you must call the `usconnect` function to define the target IP address and port for all packets sent via `usend`. Furthermore, this restricts incoming traffic: only packets arriving from the specified IP address and port will be accepted.

## Functions

`int uethNumDevices()`

`int uethDeviceInfo(size_t index, UEthDeviceInfo* outDeviceInfo)`

`int usocket(uint protocol)`

`int usbind(int sd, ushort port)`

`int usclose(int sd)`

`int ussend(int sd, const(void)* payload, size_t length)`

`int ussendto(int sd, IPv4Addr ip, ushort port, const(void)* payload, size_t length)`

`long usrecv(int sd, void* buffer, size_t capacity)`

`long usrecvfrom(int sd, void* buffer, size_t capacity, IPv4Addr* outIp, ushort* outPort)`

`int uslisten(int sd, uint backlog)`

`int usaccept(int sd, UIPv4Addr* outIp, ushort* outPort)`

`int usconnect(int sd, UIPv4Addr ip, ushort port)`

`int usdisconnect(int sd)`

`int usshutdown(int sd, uint how)`

`int uspoll(UPollEntry* entries, size_t numEntries, ulong timeoutMs)`

`int usinfo(int sd, USocketInfo* outInfo)`

`int udnsResolve(const(char)* namePtr, size_t nameLen, UDnsResult* outResult)`

`int udnsServer(UIPv4Addr* outIp)`
