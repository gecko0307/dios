# Inter-process Communication

IPC is how separate processes on a computer exchange data. DIOS provides a minimal, kernel-mediated message-passing API. Processes send discrete, bounded messages to numbered endpoints; the kernel queues each message in the destination endpoint's inbox.

## The basic model

DIOS follows a "shared nothing" principle. An endpoint is an inbox owned by a process. A process creates one with `ipcEndpointCreate`, then gives its numeric ID to the programs that need to contact it. The ID is not a pointer and cannot be used to read another process's memory.

Each message contains up to 256 bytes. Sending copies the payload into the kernel's queue, and receiving copies it into the receiver's buffer. The receiver gets metadata containing the sender's endpoint and process ID; the kernel supplies this metadata, so a sender cannot claim to be another
process. A sender may use endpoint `0` to send without identifying a reply endpoint.

Messages are queued, so the sender does not have to wait for the receiver to run. Sending either queues the entire message or returns an error: it does not wait for space. Each inbox holds up to 32 messages. A full inbox returns `IPC_ERR_FULL`; the application must decide whether to retry,
wait by another mechanism, or discard the work. If the receiver's buffer is too small, the message stays queued and the required size is reported.

Receiving can be non-blocking (`ipcTryReceive`), wait for one endpoint (`ipcReceive`), or wait for any of several endpoints (`ipcWait`). Waiting blocks the task instead of polling. A timeout can be supplied; waiting indefinitely is also possible.

By default, only the endpoint's owner can send to it. An owner can also:

- create a public endpoint, which accepts sends from any process;
- grant a specific process permission to send to an endpoint.

There is also a convenient reply rule: if a process sends a message from one of its own endpoints, the recipient is allowed to send back to that endpoint. A typical request/reply exchange therefore does not require the client to make its reply inbox public. Up to eight recent reply peers are
remembered per source endpoint; their permission is revoked when they exit, and the endpoint must remain open for a reply to reach it. Use timeouts because a process may exit without replying.

Endpoints are not thread-safe: only one thread should receive from a given endpoint at a time. Closing an endpoint drops its queued messages; when a process exits, its endpoints are closed and its grants are revoked.

The current implementation allows up to 64 endpoints per process and 1024 open endpoints system-wide. An endpoint can have up to 16 explicit process grants. `ipcWait` can watch up to 16 endpoints at once.

DIOS also reserves endpoint ID `1` for an optional broker. The first process to call
`ipcBrokerBegin` owns this endpoint. The broker can be used as a rendezvous point between
non-privileged processes. The kernel sends it a process-exit notification when a process exits.

## How it compares with other IPC styles

| IPC style | How it works | Difference from DIOS |
| --- | --- | --- |
| **Pipes and FIFOs** | A byte stream flows between connected readers and writers. | DIOS preserves message boundaries and addresses an inbox by endpoint ID; it does not expose a continuous stream. |
| **Sockets** | Connected or connectionless communication, often stream- or datagram-based; socket APIs can also support networking. | DIOS endpoints are local numeric inboxes, with no connect/listen session or network transport. Its small messages and API are much narrower than general-purpose sockets. |
| **Shared memory** | Processes access the same memory region and coordinate using synchronization primitives. | Shared memory can avoid copying and is better suited for large data, but synchronization is the application's responsibility. DIOS IPC copies small messages and keeps the queueing and delivery step in the kernel. |
| **Signals / event notifications** | A process receives a small notification that something happened, often with little or no payload. | DIOS messages can carry a small payload and multiple messages can wait in an inbox. |
| **Message queues / port-based IPC** | Messages are sent to a queue or named/identified port, often with kernel-mediated access checks. | This is the closest conceptual match. DIOS uses fixed-size, bounded inboxes and simple numeric IDs and permissions; it does not provide a general port-capability system, large-message transfer, or a complex message descriptor format. |

## When to IPC

DIOS IPC is not suited to exchange large data. Use it for small control messages and request/reply protocols between processes. For example, sending notifications or asking a service to do something.

## Desktop notifications

Applications can call `unotify(title, content)` from `ulib.sys.dios.notification`. The request goes to
the well-known sysbroker endpoint, and the sysbroker relays it to the desktop manager's private
notification endpoint. The desktop manager owns the presentation; the sysbroker only provides the
stable entry point and routing. The desktop registers its endpoint with the broker and refreshes
that registration periodically.

The current desktop shows one top-right toast at a time for five seconds. Titles are limited to 64
bytes and content to 184 bytes; together they occupy at most 248 bytes of the 256-byte message
(the rest is the protocol header). `unotify` waits up to one second for the broker to confirm that
the message was queued to the desktop and returns 0 on success or a negative IPC/notification
error (including `NOTIFY_ERR_NO_DESKTOP` if no desktop is registered). Start `/bin/sysbroker.elf`
before the desktop; the standard startup script does this automatically.

```d
if (unotify("Build complete", "The project compiled successfully.") < 0)
    uputs("Could not display notification\n");
```
