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
module ulib.libc.stdint;

alias int8_t = byte;
alias int16_t = short;
alias int32_t = int;
alias int64_t = long;

alias uint8_t = ubyte;
alias uint16_t = ushort;
alias uint32_t = uint;
alias uint64_t = ulong;

alias int_least8_t = byte;
alias int_least16_t = short;
alias int_least32_t = int;
alias int_least64_t = long;

alias uint_least8_t = ubyte;
alias uint_least16_t = ushort;
alias uint_least32_t = uint;
alias uint_least64_t = ulong;

alias int_fast8_t = byte;
alias int_fast16_t = long;
alias int_fast32_t = long;
alias int_fast64_t = long;

alias uint_fast8_t = ubyte;
alias uint_fast16_t = ulong;
alias uint_fast32_t = ulong;
alias uint_fast64_t = ulong;

alias intmax_t = long;
alias intptr_t = long;
alias uintmax_t = ulong;
alias uintptr_t = ulong;

alias wchar_t = wchar;

alias c_int = int;
alias c_uint = uint;

alias c_long = long;
alias c_ulong = ulong;

alias c_longlong = long;
alias c_ulonglong = ulong;
