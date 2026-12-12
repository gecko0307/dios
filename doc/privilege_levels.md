# Privilege Levels

DIOS kernel implements a right management system known as privilege levels. Because the system is single-user, there are no superuser and file permissions. Rights are granted per-process. Currently there are three privilege levels:

- **Level 0** - no privileges, an ordinary process. Restricted FS access. Can't shutdown/reboot, mount/unmount, can't kill level 0 processes it didn't spawn itself, can't kill level 1/2 processes, can't become an IPC broker or a graphics server.
- **Level 1** - elevated/server privileges. Can kill any level-0 processes, shutdown/reboot, become an IPC broker or a graphics server. Still doesn't have full access to the filesystem. GFXD and the System Broker work on this level.
- **Level 2** - administrator privileges. Includes everything from Level 1 + full access to the filesystem. Can kill level 1 processes.

`uspawn` always launches a new process at level 0. To launch at a higher level, use `uprivSpawn`.

GFXD and the System Broker need level 1.

`run -l1 NAME` in the kernel shell starts a program at level 1.

`run -l2 NAME` in the kernel shell starts a program at level 2.

If any process wants to raise its privilege level, or spawn a process with a non-zero privilege level, the kernel shell will be displayed with an administrator password prompt.

To run any program with a given privilege level from the user-space terminal, `admin` command is used (similar to `sudo` in Unix). For example:

```
admin -2 write /etc/something.txt Hello
```

`admin` itself is a user-space program `/bin/admin.elf`.

Most user tasks don't require server/administrator rights. Use `admin` carefully, and only when it is necessary.
