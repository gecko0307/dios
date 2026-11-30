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

import ulib.dios;
import ulib.math;
import libc = ulib.libc.math;

__gshared int passed;
__gshared int failed;

private void check(bool condition, const(char)* name)
    @nogc nothrow
{
    if (condition)
    {
        passed++;
        uprintf("[PASS] %s\n", name);
    }
    else
    {
        failed++;
        uprintf("[FAIL] %s\n", name);
    }
}

// libc math tests
void main(string[] args)
{
    // fabs
    check(libc.fabs(3.0) == 3.0, "fabs positive");
    check(libc.fabs(-3.0) == 3.0, "fabs negative");
    check(libc.fabs(0.0) == 0.0 && !libc.signbit(fabs(0.0)), "fabs +zero");
    check(libc.fabs(-0.0) == 0.0 && !libc.signbit(fabs(-0.0)), "fabs -zero");
    check(libc.fabs(3.0f) == 3.0f, "fabsf positive");
    check(libc.fabs(-3.0f) == 3.0f, "fabsf negative");
    check(libc.fabsl(3.0L) == 3.0L, "fabsl positive");
    check(libc.fabsl(-3.0L) == 3.0L, "fabsl negative");
    check(!libc.signbit(libc.fabsl(-0.0L)), "fabsl -zero");
    
    // signbit
    check(!libc.signbit(1.0), "signbit positive");
    check(libc.signbit(-1.0), "signbit negative");
    check(!libc.signbit(0.0), "signbit +zero");
    check(libc.signbit(-0.0), "signbit -zero");
    
    // copysign
    check(libc.copysign(3.0, -1.0) == -3.0, "copysign negative sign");
    check(libc.copysign(-3.0, 1.0) == 3.0, "copysign positive sign");
    check(libc.signbit(libc.copysign(3.0, -0.0)), "copysign from -zero");
    check(!libc.signbit(libc.copysign(-3.0, 0.0)), "copysign from +zero");
    check(libc.copysign(3.0f, -1.0) == -3.0f, "copysign mixed types");
    check(libc.copysign(3.0L, -1.0L) == -3.0L, "copysign long double negative");
    check(libc.copysign(-3.0L, 1.0L) == 3.0L, "copysign long double positive");
    check(libc.copysign(3.0L, -1.0) == -3.0L, "copysign long double / double");
    check(libc.copysign(3.0, -1.0f) == -3.0, "copysign double / float");
    
    // div
    auto d1 = libc.div(10, 3);
    check(d1.quot == 3 && d1.rem == 1, "div positive");
    auto d2 = libc.div(-10, 3);
    check(d2.quot == -3 && d2.rem == -1, "div negative numerator");
    auto d3 = libc.div(10, -3);
    check(d3.quot == -3 && d3.rem == 1, "div negative denominator");
    auto d4 = libc.div(-10, -3);
    check(d4.quot == 3 && d4.rem == -1, "div both negative");
    auto d5 = libc.div(9, 3);
    check(d5.quot == 3 && d5.rem == 0, "div exact");
    auto d6 = libc.div(0, 5);
    check(d6.quot == 0 && d6.rem == 0, "div zero numerator");
    auto d7 = libc.div(1, 2);
    check(d7.quot == 0 && d7.rem == 1, "div quotient zero");
    
    // fmod
    check(libc.fmod(5.5f, 2.0f) == 1.5f, "fmodf positive");
    check(libc.fmod(-5.5f, 2.0f) == -1.5f, "fmodf negative numerator");
    check(libc.fmod(5.5f, -2.0f) == 1.5f, "fmodf negative denominator");
    check(libc.fmod(-5.5f, -2.0f) == -1.5f, "fmodf both negative");
    check(libc.fmod(6.0f, 3.0f) == 0.0f, "fmodf exact");
    check(libc.fmod(1.0f, 2.0f) == 1.0f, "fmodf abs(x) < abs(y)");
    check(libc.fmod(-0.0f, 2.0f) == 0.0f && libc.signbit(libc.fmod(-0.0f, 2.0f)), "fmodf negative zero");
    check(libc.fmod(5.5, 2.0) == 1.5, "fmod positive");
    check(libc.fmod(-5.5, 2.0) == -1.5, "fmod negative numerator");
    check(libc.fmod(5.5, -2.0) == 1.5, "fmod negative denominator");
    check(libc.fmod(-5.5, -2.0) == -1.5, "fmod both negative");
    check(libc.fmod(6.0, 3.0) == 0.0, "fmod exact");
    check(libc.fmod(1.0, 2.0) == 1.0, "fmod abs(x) < abs(y)");
    check(libc.fmod(-0.0, 2.0) == 0.0 && libc.signbit(libc.fmod(-0.0, 2.0)), "fmod negative zero");

    uprintf("\nResults: %d passed, %d failed\n", passed, failed);
}
