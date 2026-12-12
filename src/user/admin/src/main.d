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

import ulib.core.io;
import ulib.sys.dios;
import ulib.text.str;

// Build prefix + name + suffix in `out_` and say whether that is a file.
bool shellProgramAt(const(char)* prefix, const(char)* name, const(char)* suffix, char* out_) @nogc nothrow
{
    uint n = 0;
    while (*prefix != 0 && n + 1 < FS_PATH_MAX)
        out_[n++] = *prefix++;
    while (*name != 0 && n + 1 < FS_PATH_MAX)
        out_[n++] = *name++;
    while (*suffix != 0 && n + 1 < FS_PATH_MAX)
        out_[n++] = *suffix++;
    out_[n] = 0;
    UStat st;
    return ustat(out_, &st) == 0 && !st.isDir;
}

/// Find the program file: the name as a path, then with ".elf", and
/// for a plain name (no '/') also /bin/NAME and /bin/NAME.elf of the root file system.
bool resolveProgram(const(char)* name, char* out_) @nogc nothrow
{
    if (name[0] == 0)
        return false;
    bool plain = true;
    for (const(char)* p = name; *p != 0; p++)
        if (*p == '/')
            plain = false;

    if (!plain || *name == '.')
        return shellProgramAt("", name, "", out_) || shellProgramAt("", name, ".elf", out_);
    return shellProgramAt("", name, "", out_) || shellProgramAt("", name, ".elf", out_) ||
           shellProgramAt("/bin/", name, "", out_) || shellProgramAt("/bin/", name, ".elf", out_);
}

int main(string[] argv)
{
    auto nameLen = uprocName(null, 0);
    if (nameLen <= 0)
        return 1;
    
    char* nameBuffer = cast(char*)umalloc(nameLen);
    if (nameBuffer is null)
        return 1;
    scope(exit)
        ufree(nameBuffer);
    
    if (uprocName(nameBuffer, nameLen) != nameLen)
        return 1;
    
    uint level = 2;
    size_t i = 0;
    if (i < argv.length && (argv[i] == "-1" || argv[i] == "-2"))
    {
        level = argv[i][1] - '0';
        i++;
    }
    if (i >= argv.length)
    {
        printFmtLn("usage: {0} [-1|-2] PROGRAM [ARGS...]", nameBuffer[0..cast(size_t)nameLen]);
        return 2;
    }

    char[FS_PATH_MAX] path;
    if (!resolveProgram(argv[i].ptr, path.ptr))
    {
        printLn("Program not found: {0}", argv[i]);
        return 1;
    }
    
    String argsStr;
    foreach(arg; argv)
    {
        argsStr.append(" ");
        argsStr.append(argv);
    }
    const(char)* pArgsStr = (argsStr.length > 0)? argsStr.ptr : null;
    scope(exit)
        argsStr.free();

    UPrivSpawnArgs a = UPrivSpawnArgs(path.ptr, pArgsStr, SPAWN_INHERIT, level);
    long r = uprivSpawn(&a, -1); // blocks while the kernel prompt is on screen
    if (r == 0)  { printLn("admin: denied"); return 1; }
    if (r == -2) { printLn("admin: bad argument"); return 1; }
    if (r < 0)   { printLn("admin: could not start the program"); return 1; }

    //while (utaskAlive(cast(uint)r)) // SYS_TASK_ALIVE; sleep a little between checks
    //    sleepMs(50);
    
    return 0;
}
