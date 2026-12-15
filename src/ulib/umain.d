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
module umain;

/*
 * D runtime entry point.
 * Allocates an arguments array and calls compiler-generated `_Dmain`.
 * Arguments are separated by whitespace; quotes ("..." or '...') keep spaces inside one argument (see scanArg).
 */

import ulib.core.process;
import ulib.sys.dios.cpu;
import ulib.sys.dios.alloc;
import ulib.sys.dios.io;
import ulib.random.random;
import ulib.text.ascii;

private void skipSpaces(ref const(char)* p) @nogc nothrow
{
    while (*p && isWhitespace(*p))
        ++p;
}

/*
 * Reads one argument starting at `p` (which is not whitespace or the end), advances `p` past it,
 * and returns its length. If `dst` is not null, the argument is written there (without a terminator).
 *
 * Quoting rules:
 *   "..." and '...'  group characters, whitespace included, into the same argument. The other kind of
 *                    quote is an ordinary character inside. The quotes themselves are removed.
 *   \" \' \\          a backslash before a quote or another backslash gives that character literally
 *                    (outside single quotes). Any other backslash is kept as is, so "C:\dir" works.
 *   ""               an empty argument.
 * An unterminated quote runs to the end of the string.
 * Adjacent pieces form one argument: a"b c"d is a single argument "ab cd".
 */
private size_t scanArg(ref const(char)* p, char* dst) @nogc nothrow
{
    size_t len = 0;
    char quote = 0; // the quote that is open, or 0
    while (*p)
    {
        char c = *p;
        if (quote == 0 && isWhitespace(c))
            break;
        ++p;

        if (quote != '\'' && c == '\\' && (*p == '"' || *p == '\'' || *p == '\\'))
        {
            c = *p++;               // escaped character: taken literally
        }
        else if (quote == 0 && (c == '"' || c == '\''))
        {
            quote = c;              // the quote is not part of the argument
            continue;
        }
        else if (quote != 0 && c == quote)
        {
            quote = 0;
            continue;
        }

        if (dst)
            dst[len] = c;
        ++len;
    }
    return len;
}

extern(C) int _Dmain(string[] args) @nogc nothrow;

extern(C) int umain(const(char)* rawArgs)
{
    _getCPUFeatures();
    
    // Initialize the random number generator
    rndInit();
    
    const(char)* p = rawArgs;

    // First pass: count arguments and calculate string storage size.
    size_t argc = 0;
    size_t charsSize = 0;

    while (true)
    {
        skipSpaces(p);
        if (!*p)
            break;
        ++argc;
        charsSize += scanArg(p, null) + 1; // + the terminating zero byte of the argument
    }

    string[] argv;
    void* block = null;
    if (argc > 0)
    {
        // Allocate descriptors and string data in one block.
        size_t arraySize = argc * string.sizeof;
        block = umalloc(arraySize + charsSize);

        if (!block)
            return -1;

        argv = (cast(string*)block)[0..argc];

        char* dst = cast(char*)block + arraySize;
        p = rawArgs;

        // Second pass: populate the array.
        size_t index = 0;

        while (true)
        {
            skipSpaces(p);
            if (!*p)
                break;
            char* start = dst;
            size_t len = scanArg(p, dst);
            dst += len;
            *dst++ = '\0';
            argv[index++] = cast(string)start[0..len];
        }
    }

    int result = _Dmain(argv);
    
    _executeExitCallbacks();
    
    uflush_b(); // flush the output

    if (block)
        ufree(block);

    return result;
}
