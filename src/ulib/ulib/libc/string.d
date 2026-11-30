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
module ulib.libc.string;

import ulib.dios.alloc;

// Internal strtok state
private __gshared char* strtokState;

private bool isInSet(char c, const(char)* set) pure nothrow @nogc
{
    while (*set)
    {
        if (*set == c)
            return true;
        set++;
    }

    return false;
}

extern(C):

///
void* memccpy(void* dst, const(void)* src, int c, size_t n) pure nothrow @nogc
{
    ubyte* d = cast(ubyte*)dst;
    const(ubyte)* s = cast(const(ubyte)*)src;
    ubyte ch = cast(ubyte)c;

    for (size_t i = 0; i < n; i++)
    {
        d[i] = s[i];
        if (s[i] == ch)
            return d + i + 1;
    }

    return null;
}

///
void* memchr(const(void)* s, int c, size_t n) pure nothrow @nogc
{
    const(ubyte)* p = cast(const(ubyte)*)s;
    ubyte ch = cast(ubyte)c;

    for (size_t i = 0; i < n; i++)
    {
        if (p[i] == ch)
            return cast(void*)(p + i);
    }

    return null;
}

/**
 * Returns 0 if the memory blocks are identical,
 * a negative number if the first differing byte in `vl` is less
 * than the corresponding byte in `vr`, and a positive number if it is greater.
 */
int memcmp(const(void)* vl, const(void)* vr, size_t n) pure nothrow @nogc
{
    ubyte* l = cast(ubyte*)vl;
    ubyte* r = cast(ubyte*)vr;
    for (; n && *l == *r; n--, l++, r++) {}
    return n ? *l - *r : 0;
}

///
void* memcpy(void* dst, const(void)* src, size_t n) pure nothrow @nogc
{
    ubyte* d = cast(ubyte*)dst;
    const(ubyte)* s = cast(const(ubyte)*)src;
    for (size_t i = 0; i < n; i++)
        d[i] = s[i];
    return dst;
}

///
void* memmove(void* dst, const(void)* src, size_t n) pure nothrow @nogc
{
    ubyte* d = cast(ubyte*)dst;
    const(ubyte)* s = cast(const(ubyte)*)src;
    if (d < s)
    {
        for (size_t i = 0; i < n; i++)
            d[i] = s[i];
    }
    else
    {
        for (size_t i = n; i > 0; i--)
            d[i - 1] = s[i - 1];
    }
    return dst;
}

///
void* memset(void* dst, int c, size_t n) pure nothrow @nogc
{
    ubyte* p = cast(ubyte*)dst;
    for (size_t i = 0; i < n; i++)
        p[i] = cast(ubyte)c;
    return dst;
}

///
char* strcat(char* dst, const(char)* src) pure nothrow @nogc
{
    char* d = dst;
    while (*d)
        d++;
    while ((*d++ = *src++) != 0) {}
    return dst;
}

///
char* strchr(const(char)* s, int c) pure nothrow @nogc
{
    char ch = cast(char)c;
    while (true)
    {
        if (*s == ch)
            return cast(char*)s;

        if (*s == 0)
            return null;

        s++;
    }
}

///
int strcmp(const(char)* s1, const(char)* s2) pure nothrow @nogc
{
    const(ubyte)* a = cast(const(ubyte)*)s1;
    const(ubyte)* b = cast(const(ubyte)*)s2;

    while (*a && *a == *b)
    {
        a++;
        b++;
    }

    return cast(int)*a - cast(int)*b;
}

// No locale support yet: equivalent to strcmp
int strcoll(const(char)* s1, const(char)* s2) pure nothrow @nogc
{
    return strcmp(s1, s2);
}

///
char* strcpy(char* dst, const(char)* src) pure nothrow  @nogc
{
    char* d = dst;
    while ((*d++ = *src++) != 0) {}
    return dst;
}

///
size_t strcspn(const(char)* s, const(char)* reject) pure nothrow @nogc
{
    size_t n = 0;

    while (s[n] && !isInSet(s[n], reject))
        n++;

    return n;
}

/// Duplicate a null-terminated string.
char* strdup(const(char)* s) nothrow @nogc
{
    size_t len = strlen(s) + 1;

    char* dst = cast(char*)umalloc(len);
    if (dst is null)
        return null;

    memcpy(dst, s, len);
    return dst;
}

// TODO
// char* strerror(int errnum);

///
size_t strlen(const(char)* s) pure nothrow  @nogc
{
    size_t n = 0;
    while (s[n] != 0)
        n++;
    return n;
}

///
char* strncat(char* dst, const(char)* src, size_t n) pure nothrow @nogc
{
    char* d = dst;

    while (*d)
        d++;

    while (n && *src)
    {
        *d++ = *src++;
        n--;
    }

    *d = 0;

    return dst;
}

///
int strncmp(const(char)* s1, const(char)* s2, size_t n) pure nothrow @nogc
{
    const(ubyte)* a = cast(const(ubyte)*)s1;
    const(ubyte)* b = cast(const(ubyte)*)s2;

    for (size_t i = 0; i < n; i++)
    {
        if (a[i] != b[i])
            return cast(int)a[i] - cast(int)b[i];

        if (a[i] == 0)
            return 0;
    }

    return 0;
}

///
char* strncpy(char* dst, const(char)* src, size_t n) pure nothrow @nogc
{
    char* d = dst;
    size_t i = 0;

    for (; i < n && src[i]; i++)
        d[i] = src[i];

    for (; i < n; i++)
        d[i] = 0;

    return dst;
}

///
char* strpbrk(const(char)* s, const(char)* accept) pure nothrow @nogc
{
    while (*s)
    {
        if (isInSet(*s, accept))
            return cast(char*)s;
        s++;
    }

    return null;
}

///
char* strrchr(const(char)* s, int c) pure nothrow @nogc
{
    char ch = cast(char)c;
    const(char)* last = null;

    while (true)
    {
        if (*s == ch)
            last = s;

        if (*s == 0)
            break;

        s++;
    }

    return cast(char*)last;
}

///
size_t strspn(const(char)* s, const(char)* accept) pure nothrow @nogc
{
    size_t n = 0;
    while (s[n] && isInSet(s[n], accept))
        n++;
    return n;
}

///
char* strstr(const(char)* haystack, const(char)* needle) pure nothrow @nogc
{
    if (!*needle)
        return cast(char*)haystack;

    size_t needleLen = strlen(needle);

    while (*haystack)
    {
        if (*haystack == *needle)
        {
            size_t i = 1;

            while (i < needleLen &&
                   haystack[i] == needle[i])
                i++;

            if (i == needleLen)
                return cast(char*)haystack;
        }

        haystack++;
    }

    return null;
}

///
char* strtok_r(char* str, const(char)* delim, char** saveptr) nothrow @nogc
{
    char* s = str ? str : *saveptr;

    if (!s)
        return null;

    // Skip leading delimiters.
    while (*s && isInSet(*s, delim))
        s++;

    if (!*s)
    {
        *saveptr = s;
        return null;
    }

    char* token = s;

    // Find the end of the token.
    while (*s && !isInSet(*s, delim))
        s++;

    if (*s)
    {
        *s = 0;
        s++;
    }

    *saveptr = s;

    return token;
}

char* strtok(char* str, const(char)* delim) nothrow @nogc
{
    return strtok_r(str, delim, &strtokState);
}

// No locale support: equivalent to copying the source string.
size_t strxfrm(char* dst, const(char)* src, size_t n) pure nothrow @nogc
{
    size_t len = strlen(src);

    if (n)
    {
        size_t count = len < n - 1 ? len : n - 1;

        for (size_t i = 0; i < count; i++)
            dst[i] = src[i];

        dst[count] = 0;
    }

    return len;
}
