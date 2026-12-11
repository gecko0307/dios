# Executables

DIOS uses standard ELF64 executable format for both kernel and applications. The kernel uses `.bin` extension and is usually called `kernel64.bin`. Application binaries use `.elf` extension.

Unlike most popular *nix-based desktops, DIOS uses application icons embedded inside the binary (in the `.icon` section), however this feature is experimental and not streamlined yet. Currently a single 48x48 RGBA icon in TGA format is supported.
