import argparse
import ast
import json
import re
import subprocess
import shutil
import struct
import tarfile
import uuid
import zlib
from pathlib import Path

try:
    import tomllib
except ImportError:
    tomllib = None

ROOT = Path(__file__).parent.resolve()
DEFAULT_CONFIG_PATH = ROOT / "build.toml"

SRC_KERNEL = ROOT / "src" / "kernel"
SRC_ULIB = ROOT / "src" / "ulib"
SRC_USER = ROOT / "src" / "user"
OBJ = ROOT / "o-elf-x86_64"
OBJ_KERNEL = OBJ / "kernel"
OBJ_ULIB = OBJ / "ulib"
OBJ_USER = OBJ / "user"
BOOTDISK = ROOT / "bootdisk"      # the boot disk as a folder; "build.py cd" makes an ISO of it
KERNEL_LINKER_SCRIPT = SRC_KERNEL / "linker.ld"

# Content of bootdisk/boot/rootfs.tar, the RAM file system image
ROOTFS = ROOT / "rootfs"
ROOTFS_MAX_NODES = 768  # kernel limit for the archive (ramfs.d: RAMFS_MAX_NODES - RAMFS_TAR_RESERVE),
                        # the root, /mnt and /home included; the rest is room for files made in /home
ROOTFS_NAME_MAX = 63    # kernel limit per path component (RAMFS_NAME_MAX - 1)
ROOTFS_IGNORE = {".gitkeep", ".gitignore", ".DS_Store", "Thumbs.db"}

# What a bootable medium (the USB stick; UEFI) needs, relative to bootdisk/
BOOTDISK_REQUIRED = [
    "EFI/BOOT/BOOTX64.EFI",
    "boot/limine.conf",
    "boot/kernel64.bin",
    "boot/rootfs.tar",
]

LDC = shutil.which("ldc2")
NASM = shutil.which("nasm")
LD = shutil.which("ld.lld")
AR = shutil.which("llvm-ar")
XORRISO = shutil.which("xorriso")

DEFAULT_CONFIG = {
    "build": {
        "default_target": "all",  # "all" | "kernel" | "ulib" | "user" | "rootfs" | "cd" | "usb"
        "pack_rootfs": True,      # pack rootfs/ into bootdisk/boot/rootfs.tar
        "rootfs_programs": [],    # programs of bootdisk/bin (user_out) to put in rootfs.tar as /bin/NAME
        "debug": False,
        "ulib_out": "bootdisk/lib/libulib.a",
        "user_out": "bootdisk/bin",
        "kernel_out": "bootdisk/boot/kernel64.bin",
        "iso_out": "dios64.iso",
        "usb_out": "usbstick.img",
        "fstool": "fstool",       # makes the FAT32 image of bootdisk/ for target "usb"
    },
    "flags": {
        "d_base": [
            "-c",
            "-mtriple=x86_64-none-elf",
            "-nodefaultlib",
            "--boundscheck=off",
            "--disable-red-zone",
            "--use-ctors=0",
            "--fno-exceptions",
            "--nogc",
        ],
        "d_release": ["-release"],
        "d_debug": ["-O0", "-g"],
        "d_kernel": ["-I=src/kernel", "-code-model=medium"],
        "d_ulib": ["-I=src/ulib"],
        "d_user": ["-I=src/ulib"],
        "ld_user": [
            "-m", "elf_x86_64",
            "-z", "max-page-size=0x1000",
            "-static",
            "--gc-sections",
            "-u", "_start",
        ],
        "ld_kernel": [
            "-m", "elf_x86_64",
            "-z", "max-page-size=0x1000",
            "-static",
            "--gc-sections",
            "-nostdlib",
        ],
        "nasm": ["-f", "elf64"],
    },
}


def _strip_toml_comment(line: str) -> str:
    in_quotes = False
    quote_char = ""
    escaped = False
    out = []
    for ch in line:
        if escaped:
            out.append(ch)
            escaped = False
            continue
        if ch == "\\":
            escaped = True
            out.append(ch)
            continue
        if in_quotes:
            if ch == quote_char:
                in_quotes = False
            out.append(ch)
        else:
            if ch in ('"', "'"):
                in_quotes = True
                quote_char = ch
                out.append(ch)
            elif ch == "#":
                break
            else:
                out.append(ch)
    return "".join(out).strip()


def _parse_simple_toml(text: str) -> dict:
    """Fallback TOML parser for Python < 3.11 (supports [sections], strings, bools, ints, arrays)."""
    data = {}
    current_section = data
    pending_key = None
    pending_buf = []

    for raw_line in text.splitlines():
        line = _strip_toml_comment(raw_line)
        if not line:
            continue

        if pending_key is not None:
            pending_buf.append(line)
            joined = " ".join(pending_buf)
            if joined.count("[") <= joined.count("]"):
                current_section[pending_key] = _parse_toml_value(joined)
                pending_key = None
                pending_buf = []
            continue

        section_match = re.match(r"^\[([A-Za-z0-9_.-]+)\]$", line)
        if section_match:
            sec_name = section_match.group(1)
            data.setdefault(sec_name, {})
            current_section = data[sec_name]
            continue

        if "=" not in line:
            raise RuntimeError(f"Invalid line in TOML config: {raw_line}")

        key, val_str = line.split("=", 1)
        key = key.strip()
        val_str = val_str.strip()

        if val_str.startswith("[") and val_str.count("[") > val_str.count("]"):
            pending_key = key
            pending_buf = [val_str]
        else:
            current_section[key] = _parse_toml_value(val_str)

    if pending_key is not None:
        raise RuntimeError(f"Unclosed array for key '{pending_key}' in TOML config")

    return data


def _parse_toml_value(val_str: str):
    if val_str == "true":
        return True
    if val_str == "false":
        return False
    try:
        return ast.literal_eval(val_str)
    except Exception as exc:
        raise RuntimeError(f"Cannot parse TOML value: {val_str}") from exc


def load_config(config_path: Path) -> dict:
    cfg = {
        "build": DEFAULT_CONFIG["build"].copy(),
        "flags": {k: list(v) for k, v in DEFAULT_CONFIG["flags"].items()},
    }

    if not config_path.exists():
        return cfg

    if tomllib is not None:
        with open(config_path, "rb") as f:
            user_cfg = tomllib.load(f)
    else:
        with open(config_path, "r", encoding="utf-8") as f:
            user_cfg = _parse_simple_toml(f.read())

    build_section = user_cfg.get("build", user_cfg)
    for key in cfg["build"]:
        if key in build_section:
            cfg["build"][key] = build_section[key]

    flags_section = user_cfg.get("flags", {})
    for key in cfg["flags"]:
        if key in flags_section:
            val = flags_section[key]
            if not isinstance(val, list):
                raise RuntimeError(f"Config error: [flags].{key} must be a list of strings")
            cfg["flags"][key] = [str(x) for x in val]

    programs = cfg["build"]["rootfs_programs"]
    if not isinstance(programs, list) or not all(isinstance(x, str) and x for x in programs):
        raise RuntimeError("Config error: [build].rootfs_programs must be a list of program file names")

    valid_targets = {"all", "kernel", "ulib", "user", "rootfs", "cd", "usb"}
    if cfg["build"]["default_target"] not in valid_targets:
        raise RuntimeError(
            f"Invalid default_target '{cfg['build']['default_target']}' in {config_path}. "
            f"Expected one of: {', '.join(sorted(valid_targets))}"
        )

    return cfg

def build_flag_sets(cfg: dict) -> dict:
    flags = cfg["flags"]
    is_debug = bool(cfg["build"]["debug"])
    mode_flags = flags["d_debug"] if is_debug else flags["d_release"]

    return {
        "d_kernel": [*flags["d_base"], *mode_flags, *flags["d_kernel"]],
        "d_ulib": [*flags["d_base"], *mode_flags, *flags["d_ulib"]],
        "d_user": [*flags["d_base"], *mode_flags, *flags["d_user"]],
        "ld_user": flags["ld_user"],
        "ld_kernel": [
            "-T", str(KERNEL_LINKER_SCRIPT.relative_to(ROOT)),
            *flags["ld_kernel"],
        ],
        "nasm": flags["nasm"],
    }


def require(**tools):
    """Fail early with a clear message when a needed tool is missing."""
    for name, path in tools.items():
        if not path:
            raise RuntimeError(f"{name} not found")


def run(args):
    args = [str(arg) for arg in args]
    print("+", subprocess.list2cmdline(args))
    subprocess.run(args, cwd=ROOT, check=True)


def compile_d(path, src, obj_dir, flags, incremental=False):
    relative = path.relative_to(src)
    output = obj_dir / relative.with_suffix(".o")
    output.parent.mkdir(parents=True, exist_ok=True)
    if incremental and output.exists() and output.stat().st_mtime >= path.stat().st_mtime:
        return output
    run([
        LDC,
        *flags,
        str(path.relative_to(ROOT)),
        f"-of={output.relative_to(ROOT)}",
    ])
    return output


def compile_asm(path, src, obj_dir, nasm_flags, incremental=True):
    relative = path.relative_to(src)
    output = obj_dir / relative.with_suffix(".s.o")
    output.parent.mkdir(parents=True, exist_ok=True)
    if incremental and output.exists() and output.stat().st_mtime >= path.stat().st_mtime:
        return output
    run([
        NASM,
        *nasm_flags,
        "-o", str(output.relative_to(ROOT)),
        str(path.relative_to(ROOT)),
    ])
    return output


def collect_and_compile(src_dir, obj_dir, d_flags, nasm_flags, incremental_d=False, incremental_asm=True):
    if not src_dir.is_dir():
        raise RuntimeError(f"Source directory not found: {src_dir}")
    d_files = sorted(src_dir.rglob("*.d"))
    asm_files = sorted(src_dir.rglob("*.s"))
    objects = []
    for path in d_files:
        objects.append(compile_d(path, src_dir, obj_dir, d_flags, incremental=incremental_d))
    for path in asm_files:
        objects.append(compile_asm(path, src_dir, obj_dir, nasm_flags, incremental=incremental_asm))
    return objects


def compile_ulib(ulib_out: Path, flag_sets: dict):
    require(ldc2=LDC, nasm=NASM, **{"llvm-ar": AR})
    objects = collect_and_compile(
        SRC_ULIB, OBJ_ULIB, flag_sets["d_ulib"], flag_sets["nasm"],
        incremental_d=False, incremental_asm=True
    )
    ulib_out.parent.mkdir(parents=True, exist_ok=True)
    if ulib_out.exists():
        ulib_out.unlink()
    run([
        AR,
        "rcs",
        str(ulib_out.relative_to(ROOT)),
        *[str(obj.relative_to(ROOT)) for obj in objects],
    ])


def find_user_programs(only=None):
    """The programs of src/user: every subfolder that has a src/ folder with D sources.

    Returns a list of (name, folder, elf name). The elf name is "targetName" of the program's
    dub.json when it has one, otherwise "<folder>.elf". `only` is an optional list of folder names.
    """
    if not SRC_USER.is_dir():
        raise RuntimeError(f"Source directory not found: {SRC_USER}")
    programs = []
    for folder in sorted(p for p in SRC_USER.iterdir() if p.is_dir()):
        if not (folder / "src").is_dir() or not any((folder / "src").rglob("*.d")):
            continue
        elf = f"{folder.name}.elf"
        dub = folder / "dub.json"
        if dub.is_file():
            try:
                elf = json.loads(dub.read_text(encoding="utf-8")).get("targetName", elf)
            except ValueError as exc:
                raise RuntimeError(f"{dub.relative_to(ROOT)}: {exc}") from exc
        programs.append((folder.name, folder, elf))
    if only:
        known = {name for name, _, _ in programs}
        missing = [name for name in only if name not in known]
        if missing:
            raise RuntimeError(f"Unknown program(s) in src/user: {', '.join(missing)} "
                               f"(have: {', '.join(sorted(known)) or 'none'})")
        programs = [p for p in programs if p[0] in only]
    return programs


def compile_user(user_out: Path, ulib_out: Path, flag_sets: dict, only=None):
    """Build the programs of src/user and write the ELF files to `user_out` (rootfs/bin by default).

    Each program is its folder's src/ compiled against src/ulib (and itself) and linked with the ulib archive
    (build the 'ulib' target first). The linker script is the program's own linker.ld, or the
    shared src/user/linker.ld.
    """
    require(ldc2=LDC, **{"ld.lld": LD})
    if not ulib_out.is_file():
        raise RuntimeError(f"{ulib_out.relative_to(ROOT)} does not exist yet: build ulib first")
    programs = find_user_programs(only)
    if not programs:
        print("user: no programs found in src/user")
        return
    user_out.mkdir(parents=True, exist_ok=True)
    for name, folder, elf in programs:
        script = folder / "linker.ld"
        if not script.is_file():
            script = SRC_USER / "linker.ld"
        if not script.is_file():
            raise RuntimeError(f"user/{name}: no linker.ld (neither in {folder.relative_to(ROOT)} nor in src/user)")
        src = folder / "src"
        embed = folder / "embed"
        # the program's own src/ is an import path too ("import wm;" finds src/wm.d)
        d_flags = [*flag_sets["d_user"], f"-I={src.relative_to(ROOT).as_posix()}", f"-J={embed.relative_to(ROOT).as_posix()}"]
        objects = [
            compile_d(path, src, OBJ_USER / name, d_flags, incremental=False)
            for path in sorted(src.rglob("*.d"))
        ]
        out = user_out / elf
        run([
            LD,
            *flag_sets["ld_user"],
            "-T", str(script.relative_to(ROOT)),
            "-o", str(out.relative_to(ROOT)),
            *[str(obj.relative_to(ROOT)) for obj in objects],
            str(ulib_out.relative_to(ROOT)),
        ])
        print(f"Compiled user program {out.relative_to(ROOT)}")


def compile_kernel(kernel_out: Path, flag_sets: dict):
    require(ldc2=LDC, nasm=NASM, **{"ld.lld": LD})
    objects = collect_and_compile(
        SRC_KERNEL, OBJ_KERNEL, flag_sets["d_kernel"], flag_sets["nasm"],
        incremental_d=False, incremental_asm=True
    )
    kernel_out.parent.mkdir(parents=True, exist_ok=True)
    run([
        LD,
        *flag_sets["ld_kernel"],
        "-o", str(kernel_out.relative_to(ROOT)),
        *[str(obj.relative_to(ROOT)) for obj in objects],
    ])
    print(f"Compiled kernel {kernel_out.relative_to(ROOT)}")


def build_rootfs(user_out: Path, programs):
    """Pack the folder rootfs/ into bootdisk/boot/rootfs.tar (plain ustar, read by src/kernel/dios/core/ramfs.d).

    `programs` (build.toml: rootfs_programs) are file names in `user_out` (bootdisk/bin) that are
    added to the archive as bin/NAME as well; the rootfs/ folder itself is not touched.
    """
    if not ROOTFS.is_dir():
        raise RuntimeError(f"rootfs folder not found: {ROOTFS}")
    out = BOOTDISK / "boot" / "rootfs.tar"
    out.parent.mkdir(parents=True, exist_ok=True)
    entries = []
    for path in sorted(ROOTFS.rglob("*")):
        if path.name in ROOTFS_IGNORE:
            continue
        rel = path.relative_to(ROOTFS).as_posix()
        if path.is_symlink():
            raise RuntimeError(f"rootfs: symbolic links are not supported: {rel}")
        if not (path.is_dir() or path.is_file()):
            continue
        if len(rel) > 100 or any(len(part) > ROOTFS_NAME_MAX for part in rel.split("/")):
            raise RuntimeError(f"rootfs: path too long (max 100 characters, {ROOTFS_NAME_MAX} per name): {rel}")
        entries.append((rel, path))

    taken = {rel for rel, _ in entries}
    for name in programs:
        elf = user_out / name
        if not elf.is_file() and (user_out / f"{name}.elf").is_file():
            elf = user_out / f"{name}.elf"
        if not elf.is_file():
            raise RuntimeError(f"rootfs_programs: {name} not found in {user_out.relative_to(ROOT)} (build the programs first)")
        rel = f"bin/{elf.name}"
        if rel in taken:
            raise RuntimeError(f"rootfs_programs: {rel} is already in rootfs/")
        if len(elf.name) > ROOTFS_NAME_MAX:
            raise RuntimeError(f"rootfs_programs: name too long: {elf.name}")
        taken.add(rel)
        entries.append((rel, elf))

    if len(entries) + 2 > ROOTFS_MAX_NODES:
        raise RuntimeError(f"rootfs: {len(entries)} entries, the kernel takes at most {ROOTFS_MAX_NODES - 2}")

    with tarfile.open(out, "w", format=tarfile.USTAR_FORMAT) as tar:
        for rel, path in entries:
            info = tarfile.TarInfo(rel)
            info.mtime = int(path.stat().st_mtime)
            if path.is_dir():
                info.type = tarfile.DIRTYPE
                info.mode = 0o755
                tar.addfile(info)
            else:
                info.size = path.stat().st_size
                info.mode = 0o755 if rel.startswith("bin/") else 0o644
                with open(path, "rb") as f:
                    tar.addfile(info, f)
    extra = f" + {len(programs)} program(s)" if programs else ""
    print(f"rootfs: {out.relative_to(ROOT)} from {ROOTFS.relative_to(ROOT)}/{extra} "
          f"({len(entries)} entries, {out.stat().st_size} bytes)")


# --- USB stick image ---------------------------------------------------------------------------

SECTOR = 512
GPT_ENTRIES = 128
GPT_ENTRY_SIZE = 128
GPT_ENTRY_SECTORS = GPT_ENTRIES * GPT_ENTRY_SIZE // SECTOR      # 32
ESP_TYPE = uuid.UUID("C12A7328-F81F-11D2-BA4B-00A0C93EC93B")
ESP_START = 2048                                                 # 1 MiB


def _crc32(data: bytes) -> int:
    return zlib.crc32(data) & 0xFFFFFFFF


def _gpt_header(current, backup, first_usable, last_usable, disk_guid, entries_lba, entries_crc) -> bytes:
    h = struct.pack(
        "<8sIIIIQQQQ16sQIII",
        b"EFI PART", 0x00010000, 92, 0, 0,
        current, backup, first_usable, last_usable,
        disk_guid.bytes_le, entries_lba, GPT_ENTRIES, GPT_ENTRY_SIZE, entries_crc,
    )
    h = h[:16] + struct.pack("<I", _crc32(h)) + h[20:]          # CRC is computed with its field zero
    return h.ljust(SECTOR, b"\0")


def wrap_gpt(fat_image: Path, output: Path):
    """Put a bare FAT32 image into a GPT disk image as its only partition, an EFI System Partition
    (primary and backup GPT, protective MBR). The FAT32 'hidden sectors' field is set to the
    partition's start, in the boot sector and in its backup."""
    fat_size = fat_image.stat().st_size
    part_sectors = (fat_size + SECTOR - 1) // SECTOR
    start = ESP_START
    part_end = start + part_sectors - 1
    total = start + part_sectors + GPT_ENTRY_SECTORS + 1         # room for the backup entries and header
    total = (total + 2047) // 2048 * 2048                        # whole MiB
    last = total - 1
    first_usable = 2 + GPT_ENTRY_SECTORS
    last_usable = last - GPT_ENTRY_SECTORS - 1
    disk_guid = uuid.uuid4()

    entry = struct.pack("<16s16sQQQ72s", ESP_TYPE.bytes_le, uuid.uuid4().bytes_le,
                        start, part_end, 0, "EFI System".encode("utf-16-le"))
    entries = entry.ljust(GPT_ENTRIES * GPT_ENTRY_SIZE, b"\0")
    entries_crc = _crc32(entries)

    mbr = bytearray(SECTOR)                                      # protective MBR
    mbr[446:462] = struct.pack("<B3sB3sII", 0x00, b"\x00\x02\x00", 0xEE, b"\xFF\xFF\xFF",
                               1, min(total - 1, 0xFFFFFFFF))
    mbr[510:512] = b"\x55\xAA"

    primary = _gpt_header(1, last, first_usable, last_usable, disk_guid, 2, entries_crc)
    backup = _gpt_header(last, 1, first_usable, last_usable, disk_guid, last - GPT_ENTRY_SECTORS, entries_crc)

    output.parent.mkdir(parents=True, exist_ok=True)
    with open(output, "wb") as out:
        out.truncate(total * SECTOR)
        out.seek(0)
        out.write(mbr)
        out.seek(1 * SECTOR)
        out.write(primary)
        out.seek(2 * SECTOR)
        out.write(entries)
        out.seek(start * SECTOR)
        with open(fat_image, "rb") as f:
            boot = f.read(SECTOR)
            f.seek(0)
            while chunk := f.read(1 << 20):
                out.write(chunk)
        out.seek((last - GPT_ENTRY_SECTORS) * SECTOR)
        out.write(entries)
        out.seek(last * SECTOR)
        out.write(backup)
        if boot[510:512] == b"\x55\xAA":
            out.seek(start * SECTOR + 28)
            out.write(struct.pack("<I", start))
            backup_boot = struct.unpack_from("<H", boot, 50)[0]  # BPB_BkBootSec
            if backup_boot:
                out.seek((start + backup_boot) * SECTOR + 28)
                out.write(struct.pack("<I", start))
    print(f"usb: {output.relative_to(ROOT)}: {total} sectors ({total * SECTOR // (1 << 20)} MiB), "
          f"ESP LBA {start}..{part_end}, disk GUID {disk_guid}")


def build_usb(usb_out: Path, fstool: str):
    """The USB stick image (target 'usb') for testing in an emulator: a GPT disk with one EFI System
    Partition, a FAT32 volume with the contents of bootdisk/ (made by fstool)."""
    exe = shutil.which(fstool)
    if not exe:
        raise RuntimeError(f"{fstool} not found (set 'fstool' in build.toml to its path)")
    if not BOOTDISK.is_dir():
        raise RuntimeError(f"bootdisk folder not found: {BOOTDISK}")
    missing = [n for n in BOOTDISK_REQUIRED if not (BOOTDISK / n).is_file()]
    if missing:
        raise RuntimeError(f"bootdisk is incomplete, missing: {', '.join(missing)} (build first)")
    fat = OBJ / "usbstick-fat.img"
    fat.parent.mkdir(parents=True, exist_ok=True)
    if fat.exists():
        fat.unlink()
    run([exe, "create", "-t", "fat32", BOOTDISK.relative_to(ROOT).as_posix(), "-o", fat.relative_to(ROOT).as_posix()])
    if not fat.is_file():
        raise RuntimeError(f"{fstool} did not create {fat.relative_to(ROOT)}")
    wrap_gpt(fat, usb_out)
    fat.unlink()


def build_iso(iso_out: Path, kernel_out: Path):
    """The CD image (target 'cd'): an ISO of the folder bootdisk/, bootable in BIOS and UEFI mode."""
    require(xorriso=XORRISO)
    if not BOOTDISK.is_dir():
        raise RuntimeError(f"bootdisk folder not found: {BOOTDISK}")
    for needed in (kernel_out, BOOTDISK / "boot" / "rootfs.tar"):
        if not needed.is_file():
            raise RuntimeError(f"{needed.relative_to(ROOT)} does not exist yet: build it first")
    iso_out.parent.mkdir(parents=True, exist_ok=True)
    run([
        XORRISO,
        "-as", "mkisofs",
        "-r",
        "-b", "boot/limine-bios-cd.bin",
        "-no-emul-boot",
        "-boot-load-size", "4",
        "-boot-info-table",
        "-eltorito-alt-boot",
        "-e", "boot/limine-uefi-cd.bin",
        "-no-emul-boot",
        "--efi-boot-part",
        "--efi-boot-image",
        "--protective-msdos-label",
        "-o", str(iso_out.relative_to(ROOT)),
        "./bootdisk",
    ])


def main():
    parser = argparse.ArgumentParser(
        description="Build the DIOS kernel, ulib runtime, user programs and the boot disk folder (bootdisk/); "
                    "target 'cd' makes an ISO of it."
    )
    parser.add_argument(
        "target",
        nargs="?",
        choices=["all", "kernel", "ulib", "user", "rootfs", "cd", "usb"],
        default=None,
        help="What to build (overrides build.toml): 'all', 'kernel', 'ulib', 'user' (src/user programs), "
             "'rootfs' (only repack rootfs.tar), 'cd' (only make the ISO image of bootdisk/), or "
             "'usb' (only make the USB stick image of bootdisk/).",
    )
    parser.add_argument(
        "-c", "--config",
        type=Path,
        default=DEFAULT_CONFIG_PATH,
        help="Path to TOML config file (default: build.toml).",
    )
    parser.add_argument(
        "--debug",
        action="store_true",
        help="Use debug compiler flags (overrides build.debug in config).",
    )
    parser.add_argument(
        "--release",
        action="store_true",
        help="Use release compiler flags (overrides build.debug in config).",
    )
    parser.add_argument(
        "-p", "--program",
        action="append",
        metavar="NAME",
        help="Build only this program of src/user (repeatable); implies target 'user' when no target is given.",
    )
    parser.add_argument(
        "--no-rootfs",
        action="store_true",
        help="Skip packing rootfs.tar.",
    )
    parser.add_argument(
        "--rootfs",
        action="store_true",
        help="Force packing rootfs.tar even if disabled in config.",
    )
    args = parser.parse_args()
    cfg = load_config(args.config.resolve())
    build_cfg = cfg["build"]
    
    if args.debug:
        build_cfg["debug"] = True
    elif args.release:
        build_cfg["debug"] = False
    
    flag_sets = build_flag_sets(cfg)
    
    target = args.target or ("user" if args.program else build_cfg["default_target"])
    if args.program and target not in ("all", "user"):
        parser.error("--program only applies to the 'all' and 'user' targets")
    ulib_out = (ROOT / build_cfg["ulib_out"]).resolve()
    kernel_out = (ROOT / build_cfg["kernel_out"]).resolve()
    user_out = (ROOT / build_cfg["user_out"]).resolve()
    iso_out = (ROOT / build_cfg["iso_out"]).resolve()
    usb_out = (ROOT / build_cfg["usb_out"]).resolve()
    
    if args.no_rootfs:
        should_pack_rootfs = False
    elif args.rootfs:
        should_pack_rootfs = True
    else:
        should_pack_rootfs = bool(build_cfg["pack_rootfs"])
    
    build_ulib = target in ("all", "ulib")
    build_user = target in ("all", "user")
    build_kern = target in ("all", "kernel")
    pack_image = (target in ("all", "kernel", "user", "rootfs")) and should_pack_rootfs
    make_cd = target == "cd"
    make_usb = target == "usb"
    
    if build_ulib:
        compile_ulib(ulib_out, flag_sets)
    
    if build_user:
        compile_user(user_out, ulib_out, flag_sets, args.program)

    if build_kern:
        compile_kernel(kernel_out, flag_sets)
    
    if pack_image:
        build_rootfs(user_out, build_cfg["rootfs_programs"])

    if make_cd:
        build_iso(iso_out, kernel_out)

    if make_usb:
        build_usb(usb_out, build_cfg["fstool"])

if __name__ == "__main__":
    main()