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

import ulib.sys.dios;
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

void test_fabs()
{
    check(libc.fabs(3.0) == 3.0, "fabs positive");
    check(libc.fabs(-3.0) == 3.0, "fabs negative");
    check(libc.fabs(0.0) == 0.0 && !libc.signbit(libc.fabs(0.0)), "fabs +zero");
    check(libc.fabs(-0.0) == 0.0 && !libc.signbit(libc.fabs(-0.0)), "fabs -zero");
    check(libc.fabs(3.0f) == 3.0f, "fabsf positive");
    check(libc.fabs(-3.0f) == 3.0f, "fabsf negative");
    check(libc.fabsl(3.0L) == 3.0L, "fabsl positive");
    check(libc.fabsl(-3.0L) == 3.0L, "fabsl negative");
    check(!libc.signbit(libc.fabsl(-0.0L)), "fabsl -zero");
}

void test_signbit()
{
    check(!libc.signbit(1.0), "signbit positive");
    check(libc.signbit(-1.0), "signbit negative");
    check(!libc.signbit(0.0), "signbit +zero");
    check(libc.signbit(-0.0), "signbit -zero");
}

void test_copysign()
{
    check(libc.copysign(3.0, -1.0) == -3.0, "copysign negative sign");
    check(libc.copysign(-3.0, 1.0) == 3.0, "copysign positive sign");
    check(libc.signbit(libc.copysign(3.0, -0.0)), "copysign from -zero");
    check(!libc.signbit(libc.copysign(-3.0, 0.0)), "copysign from +zero");
    check(libc.copysign(3.0f, -1.0) == -3.0f, "copysign mixed types");
    check(libc.copysign(3.0L, -1.0L) == -3.0L, "copysign long double negative");
    check(libc.copysign(-3.0L, 1.0L) == 3.0L, "copysign long double positive");
    check(libc.copysign(3.0L, -1.0) == -3.0L, "copysign long double / double");
    check(libc.copysign(3.0, -1.0f) == -3.0, "copysign double / float");
}

void test_div()
{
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
}

void test_fmod()
{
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
}

void test_remainder()
{
    check(libc.remainderf(5.0f, 2.0f) == 1.0f, "remainderf: 5 / 2");
    check(libc.remainderf(7.0f, 2.0f) == -1.0f, "remainderf: 7 / 2 (tie to even)");
    check(libc.remainderf(9.0f, 2.0f) == 1.0f, "remainderf: 9 / 2 (tie to even)");
    check(libc.remainderf(11.0f, 2.0f) == -1.0f, "remainderf: 11 / 2");
    check(libc.remainderf(-7.0f, 2.0f) == 1.0f, "remainderf: -7 / 2");
    check(libc.remainderf(5.5f, 2.0f) == -0.5f, "remainderf: 5.5 / 2");
    check(libc.remainderf(6.5f, 2.0f) == 0.5f, "remainderf: 6.5 / 2");
    check(libc.remainder(-7.0, 2.0) == 1.0, "remainder: -7 / 2");
    check(libc.remainder(5.5, 2.0) == -0.5, "remainder: 5.5 / 2");
}

void test_remquo()
{
    int q;
    float rf;
    // Basic positive values.
    q = 0;
    rf = libc.remquo(7.0f, 2.0f, &q);
    check(rf == -1.0f && q == 4, "remquo: 7 / 2");

    q = 0;
    rf = libc.remquo(9.0f, 2.0f, &q);
    check(rf == 1.0f && q == 4, "remquo: 9 / 2");

    q = 0;
    rf = libc.remquo(11.0f, 2.0f, &q);
    check(rf == -1.0f && q == 6, "remquo: 11 / 2");

    // Negative dividend.
    q = 0;
    rf = libc.remquo(-7.0f, 2.0f, &q);
    check(rf == 1.0f && q == -4, "remquo: -7 / 2");

    // Negative divisor.
    q = 0;
    rf = libc.remquo(7.0f, -2.0f, &q);
    check(rf == -1.0f && q == -4, "remquo: 7 / -2");

    // Both operands negative.
    q = 0;
    rf = libc.remquo(-7.0f, -2.0f, &q);
    check(rf == 1.0f && q == 4, "remquo: -7 / -2");

    // Ties-to-even.
    q = 0;
    rf = libc.remquo(5.0f, 2.0f, &q);
    check(rf == 1.0f && q == 2, "remquo: 5 / 2");

    q = 0;
    rf = libc.remquo(7.0f, 2.0f, &q);
    check(rf == -1.0f && q == 4, "remquo: 7 / 2 tie");

    q = 0;
    rf = libc.remquo(9.0f, 2.0f, &q);
    check(rf == 1.0f && q == 4, "remquo: 9 / 2 tie");

    // Quotient low bits.
    q = 0;
    rf = libc.remquo(17.0f, 2.0f, &q);
    check(rf == 1.0f && (q & 7) == 0, "remquo: quotient 8");

    q = 0;
    rf = libc.remquo(19.0f, 2.0f, &q);
    check(rf == -1.0f && (q & 7) == 2, "remquo: quotient 10");

    q = 0;
    rf = libc.remquo(31.0f, 2.0f, &q);
    check(rf == -1.0f && (q & 7) == 0, "remquo: quotient 16");

    // Exact division.
    q = 0;
    rf = libc.remquo(12.0f, 3.0f, &q);
    check(rf == 0.0f && q == 4, "remquo: exact division");

    // Zero numerator.
    q = 123;
    rf = libc.remquo(0.0f, 2.0f, &q);
    check(rf == 0.0f && q == 0, "remquo: zero numerator");

    // Fractional values.
    q = 0;
    rf = libc.remquo(5.5f, 2.0f, &q);
    check(rf == -0.5f && q == 3, "remquo: fractional dividend");

    q = 0;
    rf = libc.remquo(6.5f, 2.0f, &q);
    check(rf == 0.5f && q == 3, "remquo: fractional dividend 2");
}

void test_fma()
{
    double d;
    float f;

    // Basic double precision.
    d = libc.fma(2.0, 3.0, 4.0);
    check(d == 10.0, "fma: basic");

    d = libc.fma(-2.0, 3.0, 4.0);
    check(d == -2.0, "fma: negative");

    d = libc.fma(2.0, 3.0, -6.0);
    check(d == 0.0, "fma: cancellation");

    // Verify single-rounding semantics.
    d = libc.fma(
        1.0 + 0x1p-27,
        1.0 - 0x1p-27,
        -1.0
    );
    check(d == -0x1p-54, "fma: fused precision");
    
    // Basic single precision.
    f = libc.fmaf(2.0f, 3.0f, 4.0f);
    check(f == 10.0f, "fmaf: basic");

    f = libc.fmaf(-2.0f, 3.0f, 4.0f);
    check(f == -2.0f, "fmaf: negative");

    f = libc.fmaf(2.0f, 3.0f, -6.0f);
    check(f == 0.0f, "fmaf: cancellation");

    // Verify single-rounding semantics.
    f = libc.fmaf(
        1.0f + 0x1p-13f,
        1.0f - 0x1p-13f,
        -1.0f
    );
    check(f == -0x1p-26f, "fmaf: fused precision");
}

// libc math tests
void main(string[] args)
{
    test_fabs();
    test_signbit();
    test_copysign();
    test_div();
    test_fmod();
    test_remainder();
    test_remquo();
    test_fma();
    
    uprintf("\nResults: %d passed, %d failed\n", passed, failed);
    
    float f1 = libc.nanf("");
    float f2 = libc.nanf("42");
    float f3 = libc.nanf("0x1234");

    uint b1, b2, b3;
    memcpy(&b1, &f1, uint.sizeof);
    memcpy(&b2, &f2, uint.sizeof);
    memcpy(&b3, &f3, uint.sizeof);

    uprintf("nanf(\"\")       = %x\n", b1); // 0x7FC00000
    uprintf("nanf(\"42\")     = %x\n", b2); // 0x7FC0002A (0x2A == 42)
    uprintf("nanf(\"0x1234\") = %x\n", b3); // 0x7FC01234
}
