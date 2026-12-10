# Network

## Functions

`int uethNumDevices()`

`int uethDeviceInfo(size_t index, UEthDeviceInfo* outDeviceInfo)`

`int usocket(uint protocol)`

`int usbind(int sd, ushort port)`

`int usclose(int sd)`

`int ussendto(int sd, IPv4Addr ip, ushort port, const(void)* payload, size_t length)`

`long usrecvfrom(int sd, void* buffer, size_t capacity, IPv4Addr* outIp, ushort* outPort)`

`int udnsResolve(const(char)* namePtr, size_t nameLen, UDnsResult* outResult)`

`int udnsServer(UIPv4Addr* outIp)`
