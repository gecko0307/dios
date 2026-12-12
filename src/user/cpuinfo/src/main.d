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
module main;

import ldc.llvmasm;
import ulib.sys.dios;
import ulib.core.io;

struct DiagFlag
{
    ubyte bit;
    string name;
}

__gshared immutable DiagFlag[17] FLAGS_LEAF1_ECX = [
    DiagFlag(0, "sse3\0"), DiagFlag(1, "pclmul\0"), DiagFlag(5, "vmx\0"), DiagFlag(9, "ssse3\0"),
    DiagFlag(12, "fma\0"), DiagFlag(13, "cx16\0"), DiagFlag(17, "pcid\0"), DiagFlag(19, "sse4.1\0"),
    DiagFlag(20, "sse4.2\0"), DiagFlag(21, "x2apic\0"), DiagFlag(22, "movbe\0"), DiagFlag(23, "popcnt\0"),
    DiagFlag(25, "aes\0"), DiagFlag(26, "xsave\0"), DiagFlag(28, "avx\0"), DiagFlag(30, "rdrand\0"),
    DiagFlag(31, "hypervisor\0")
];

__gshared immutable DiagFlag[15] FLAGS_LEAF1_EDX = [
    DiagFlag(0, "fpu\0"), DiagFlag(4, "tsc\0"), DiagFlag(5, "msr\0"), DiagFlag(6, "pae\0"),
    DiagFlag(9, "apic\0"), DiagFlag(11, "sep\0"), DiagFlag(13, "pge\0"), DiagFlag(15, "cmov\0"),
    DiagFlag(16, "pat\0"), DiagFlag(19, "clflush\0"), DiagFlag(23, "mmx\0"), DiagFlag(24, "fxsr\0"),
    DiagFlag(25, "sse\0"), DiagFlag(26, "sse2\0"), DiagFlag(28, "htt\0")
];

__gshared immutable DiagFlag[11] FLAGS_LEAF7_EBX = [
    DiagFlag(0, "fsgsbase\0"), DiagFlag(3, "bmi1\0"), DiagFlag(5, "avx2\0"), DiagFlag(7, "smep\0"),
    DiagFlag(8, "bmi2\0"), DiagFlag(9, "erms\0"), DiagFlag(10, "invpcid\0"), DiagFlag(16, "avx512f\0"),
    DiagFlag(18, "rdseed\0"), DiagFlag(20, "smap\0"), DiagFlag(29, "sha\0")
];

__gshared immutable DiagFlag[5] FLAGS_EXT1_EDX = [
    DiagFlag(11, "syscall\0"), DiagFlag(20, "nx\0"), DiagFlag(26, "pdpe1gb\0"),
    DiagFlag(27, "rdtscp\0"), DiagFlag(29, "lm\0")
];

struct CpuidResult
{
    uint eax, ebx, ecx, edx;
}

void cpuid(uint leaf, uint subleaf, uint* regs) @nogc nothrow pure @trusted
{
    CpuidResult res = __asm!CpuidResult(
        "cpuid",
        "={ax},={bx},={cx},={dx},{ax},{cx}",
        leaf, subleaf
    );

    regs[0] = res.eax;
    regs[1] = res.ebx;
    regs[2] = res.ecx;
    regs[3] = res.edx;
}

void putReg(char* dst, uint reg) @nogc nothrow
{
    for (uint i = 0; i < 4; i++)
        dst[i] = cast(char)((reg >> (i * 8)) & 0xFF);
}

void printFlags(const(DiagFlag)* table, size_t n, uint value) @nogc nothrow
{
    for (size_t i = 0; i < n; i++)
    {
        if (value & (1u << table[i].bit))
        {
            auto s = table[i].name.ptr;
            size_t len = strlen(s);
            printFmt("{0} ", s[0..len]);
        }
    }
}

int main(string[] args)
{
    uint[4] r;

    cpuid(0, 0, r.ptr);
    uint maxLeaf = r[0];
    char[13] vendor;
    putReg(vendor.ptr, r[1]);
    putReg(vendor.ptr + 4, r[3]);
    putReg(vendor.ptr + 8, r[2]);
    vendor[12] = 0;

    cpuid(0x80000000, 0, r.ptr);
    uint maxExt = r[0];

    char[49] brand;
    brand[0] = 0;
    if (maxExt >= 0x80000004)
    {
        for (uint i = 0; i < 3; i++)
        {
            cpuid(0x80000002 + i, 0, r.ptr);
            for (uint j = 0; j < 4; j++)
                putReg(brand.ptr + i * 16 + j * 4, r[j]);
        }
        brand[48] = 0;
    }
    const(char)* b = brand.ptr;
    while (*b == ' ')
        b++;
    size_t bLen = strlen(b);
    string cpuBrand = cast(string)b[0..bLen];
    size_t vLen = strlen(vendor.ptr);
    string cpuVendor = cast(string)vendor.ptr[0..vLen];

    printFmtLn("CPU: {0}", cpuBrand);
    printFmtLn("Vendor: {0}", cpuVendor);
    
    uint leaf1Ecx = 0, leaf1Edx = 0;
    if (maxLeaf >= 1)
    {
        cpuid(1, 0, r.ptr);
        uint eax = r[0];
        leaf1Ecx = r[2];
        leaf1Edx = r[3];
        uint family = (eax >> 8) & 0xF;
        uint model = (eax >> 4) & 0xF;
        if (family == 0xF)
            family += (eax >> 20) & 0xFF;
        if ((((eax >> 8) & 0xF) == 0xF) || (((eax >> 8) & 0xF) == 6))
            model |= ((eax >> 16) & 0xF) << 4;
        printFmtLn("Family {0}, model {1}, stepping {2}", family, model, eax & 0xF);
        printFmtLn("Logical CPUs per package: {0}", (r[1] >> 16) & 0xFF);
    }
    
    if (maxExt >= 0x80000008)
    {
        cpuid(0x80000008, 0, r.ptr);
        printFmtLn("Address bits: {0} physical, {0} virtual", r[0] & 0xFF, (r[0] >> 8) & 0xFF);
    }
    if (maxExt >= 0x80000007)
    {
        cpuid(0x80000007, 0, r.ptr);
        printFmtLn("Invariant TSC: {0}", (r[3] & (1u << 8)) ? "yes" : "no");
    }
    
    print("Features: ");
    printFlags(FLAGS_LEAF1_EDX.ptr, FLAGS_LEAF1_EDX.length, leaf1Edx);
    printFlags(FLAGS_LEAF1_ECX.ptr, FLAGS_LEAF1_ECX.length, leaf1Ecx);
    if (maxLeaf >= 7)
    {
        cpuid(7, 0, r.ptr);
        printFlags(FLAGS_LEAF7_EBX.ptr, FLAGS_LEAF7_EBX.length, r[1]);
    }
    if (maxExt >= 0x80000001)
    {
        cpuid(0x80000001, 0, r.ptr);
        printFlags(FLAGS_EXT1_EDX.ptr, FLAGS_EXT1_EDX.length, r[3]);
        if (r[2] & (1u << 5))
            print("lzcnt ");
    }
    print("\n");
    
    return 0;
}
