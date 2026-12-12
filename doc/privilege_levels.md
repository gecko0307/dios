# Privilege Levels

DIOS kernel implements a right management system known as privilege levels. Because the system is single-user, there are no superuser and file permissions. Rights are granted per-process. Currently there are three privilege levels:

- **Level 0** - no privileges, an ordinary process. Restricted FS access. Can't shutdown/reboot, mount/unmount, can't kill level 0 processes it didn't spawn itself, can't kill level 1/2 processes, can't become an IPC broker or a graphics server.
- **Level 1** - elevated/server privileges. Can kill any level-0 processes, shutdown/reboot, become an IPC broker or a graphics server. Still doesn't have full access to the filesystem. GFXD and the System Broker work on this level.
- **Level 2** - administrator privileges. Includes everything from Level 1 + full access to the filesystem. Can kill level 1 processes.

`uspawn` always starts children at level 0. Currently only the kernel shell can start something above 0.

GFXD and the System Broker need level 1.

`run -l1 NAME` in the kernel shell starts a program at level 1.

Level 2 is temporarily refused because the kernel password management is now implemented yet. Until the password prompt exists, the only writers to `/bin` and `/kernel` are the kernel shell commands (`copytree`, `ramcopy`).
