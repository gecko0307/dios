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
module ulib.libc.stdlib;

import ulib.dios.sys;
import ulib.dios.alloc;
import ulib.math.base;

extern(C):

void _Exit(int code) nothrow @nogc
{
    uexit(code);
}

void exit(int code) nothrow @nogc
{
    uexit(code);
}

// TODO
// long a64l(const(char)*);
// void abort();

int abs(int v) nothrow @nogc
{
    return _absImpl(v);
}

// TODO
// int atexit(void function() callback);

// TODO
// double atof(const(char)*);
// int atoi(const(char)*);
// c_long atol(const(char)*);
// c_longlong atoll(const(char)*);

///
void* malloc(size_t size) nothrow @nogc
{
    return umalloc(size);
}

///
void* calloc(size_t count, size_t size) nothrow @nogc
{
    return ucalloc(count, size);
}

///
void* realloc(void* ptr, size_t size) nothrow @nogc
{
    return urealloc(ptr, size);
}

///
void free(void* p) nothrow @nogc
{
    ufree(p);
}

// TODO
// void *bsearch(const(void)*, const(void)*, size_t, size_t, int function(const(void)*, const(void)*));

// TODO
// double drand48();
// double erand48(ushort[3]);
// long lrand48();

// TODO
// char* getenv(const char *);

// TODO
// int getsubopt(char **, char *const *, char **);
// int grantpt(int);
// char* initstate(unsigned, char *, size_t);
// long jrand48(unsigned short[3]);
// char* l64a(long);

// TODO
// void lcong48(ushort[7]);

// TODO
// int mblen(const char *, size_t);
// size_t mbstowcs(wchar_t *restrict, const char *restrict, size_t);
// int mbtowc(wchar_t *restrict, const char *restrict, size_t);

// TODO
// int mkstemp(char *);
// long mrand48(void);
// long nrand48(unsigned short[3]);

// TODO
//char* ptsname(int);
//int putenv(char*);
//void qsort(void*, size_t, size_t, int function(const void *, const void *));

// TODO
//int rand();
//int rand_r(uint*);
//long random();

// TODO
//char* realpath(const char *restrict, char *restrict)

// TODO
// ushort seed48(ushort[3]);

// TODO
// int setenv(const char *, const char *, int);
