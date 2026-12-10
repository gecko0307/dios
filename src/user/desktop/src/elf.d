/*
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the software
to the public domain. We make this dedication for the benefit of the
public at large and to the detriment of our heirs and successors.
We intend this dedication to be an overt act of relinquishment in 
perpetuity of all present and future rights to this software under
copyright law.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR
OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

For more information, please refer to <https://unlicense.org>
*/

/*
 * ELF64 section reader
 */
module elf;

@nogc nothrow pure @safe:

private enum uint SHT_NOBITS = 8;

private align(1) struct Elf64_Ehdr
{
    ubyte[16] e_ident;
    ushort    e_type;
    ushort    e_machine;
    uint      e_version;
    ulong     e_entry;
    ulong     e_phoff;
    ulong     e_shoff;
    uint      e_flags;
    ushort    e_ehsize;
    ushort    e_phentsize;
    ushort    e_phnum;
    ushort    e_shentsize;
    ushort    e_shnum;
    ushort    e_shstrndx;
}

private align(1) struct Elf64_Shdr
{
    uint  sh_name;
    uint  sh_type;
    ulong sh_flags;
    ulong sh_addr;
    ulong sh_offset;
    ulong sh_size;
    uint  sh_link;
    uint  sh_info;
    ulong sh_addralign;
    ulong sh_entsize;
}

/**
 * Returns a slice of `elfBytes` pointing to the raw contents of `sectionName` (default `".icon"`),
 * or `null` if the file is not a valid ELF64 binary or the section does not exist.
 */
const(ubyte)[] findElf64Section(const(ubyte)[] elfBytes, string sectionName = ".icon")
{
    if (elfBytes.length < Elf64_Ehdr.sizeof)
        return [];

    const ehdr = readStruct!Elf64_Ehdr(elfBytes, 0);

    // Check ELF magic (\x7FELF), 64-bit class (2), and little-endian (1)
    if (ehdr.e_ident[0] != 0x7F ||
        ehdr.e_ident[1] != 'E'  ||
        ehdr.e_ident[2] != 'L'  ||
        ehdr.e_ident[3] != 'F'  ||
        ehdr.e_ident[4] != 2    ||
        ehdr.e_ident[5] != 1)
    {
        return [];
    }

    if (ehdr.e_shoff == 0 ||
        ehdr.e_shnum == 0 ||
        ehdr.e_shentsize < Elf64_Shdr.sizeof ||
        ehdr.e_shstrndx >= ehdr.e_shnum)
    {
        return [];
    }

    // Validate section header table bounds (overflow-safe)
    const ulong shTableBytes = cast(ulong) ehdr.e_shnum * ehdr.e_shentsize;
    if (ehdr.e_shoff > elfBytes.length || shTableBytes > elfBytes.length - ehdr.e_shoff)
        return [];

    // Locate .shstrtab
    const ulong strTabHdrOff = ehdr.e_shoff + cast(ulong) ehdr.e_shstrndx * ehdr.e_shentsize;
    const strTabHdr = readStruct!Elf64_Shdr(elfBytes, cast(size_t) strTabHdrOff);

    if (strTabHdr.sh_offset > elfBytes.length || strTabHdr.sh_size > elfBytes.length - strTabHdr.sh_offset)
        return [];

    const strTab = elfBytes[cast(size_t) strTabHdr.sh_offset .. cast(size_t) (strTabHdr.sh_offset + strTabHdr.sh_size)];

    // Scan section headers
    foreach (i; 0 .. ehdr.e_shnum)
    {
        const ulong shOff = ehdr.e_shoff + cast(ulong) i * ehdr.e_shentsize;
        const shdr = readStruct!Elf64_Shdr(elfBytes, cast(size_t) shOff);

        if (shdr.sh_type == SHT_NOBITS)
            continue;

        if (matchCString(strTab, shdr.sh_name, sectionName))
        {
            if (shdr.sh_offset > elfBytes.length || shdr.sh_size > elfBytes.length - shdr.sh_offset)
                return [];

            return elfBytes[cast(size_t) shdr.sh_offset .. cast(size_t) (shdr.sh_offset + shdr.sh_size)];
        }
    }

    return [];
}

private T readStruct(T)(const(ubyte)[] buf, size_t offset) @trusted
{
    T result = void;
    auto dst = (cast(ubyte*) &result)[0 .. T.sizeof];
    dst[] = buf[offset .. offset + T.sizeof];
    return result;
}

private bool matchCString(const(ubyte)[] strTab, uint offset, string target)
{
    if (offset >= strTab.length)
        return false;

    const tail = strTab[offset .. $];
    if (tail.length <= target.length) // need room for null terminator
        return false;

    foreach (i, char c; target)
    {
        if (tail[i] != cast(ubyte) c)
            return false;
    }

    return tail[target.length] == 0;
}
