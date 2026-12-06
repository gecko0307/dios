# System Broker

The System Broker (`/bin/sysbroker.elf`) is a core service in DIOS for managing centralized public information in the system and connecting applications with each other. Currently it routes notification messages from applications to the desktop manager. In future it will manage processes, keep a database of installed programs and perform other important tasks.

The System Broker is automatically started by the kernel via `/kernel/init.ss`.

## Desktop notifications

Applications can call `unotify(title, content)` from `ulib.sys.dios.notification`. The request goes to the well-known sysbroker endpoint, and the sysbroker relays it to the desktop manager's private notification endpoint. The desktop manager owns the presentation; the sysbroker only provides the stable entry point and routing. The desktop registers its endpoint with the broker and refreshes that registration periodically.

The current desktop shows one top-right toast at a time for five seconds. Titles are limited to 64 bytes and content to 184 bytes; together they occupy at most 248 bytes of the 256-byte message (the rest is the protocol header). `unotify` waits up to one second for the broker to confirm that the message was queued to the desktop and returns 0 on success or a negative IPC/notification error (including `NOTIFY_ERR_NO_DESKTOP` if no desktop is registered). Start `/bin/sysbroker.elf` before the desktop; the standard startup script does this automatically.

```d
if (unotify("Build complete", "The project compiled successfully.") < 0)
    uputs("Could not display notification\n");
```
