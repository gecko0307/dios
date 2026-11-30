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
module ulib.libc.math;

import ulib.libc.stdint;
import ulib.math.base;

struct div_t
{
    c_int quot;
    c_int rem;
}

struct ldiv_t
{
    c_long quot;
    c_long rem;
}

struct lldiv_t
{
    c_longlong quot;
    c_longlong rem;
}

struct imaxdiv_t
{
    intmax_t quot;
    intmax_t rem;
}

extern(C):

/*
 * Computes the absolute value of an integer number.
 */
c_int abs(c_int n) pure nothrow @nogc
{
    return _absImpl(n);
}

c_long labs(c_long n) pure nothrow @nogc
{
    return _absImpl(n);
}

// Since C99
c_longlong llabs(c_longlong n) pure nothrow @nogc
{
    return _absImpl(n);
}

// Since C99
intmax_t imaxabs(intmax_t n) pure nothrow @nogc
{
    return _absImpl(n);
}

/*
 * Computes the absolute value of a floating-point value arg.
 */
// Since C99
float fabsf(float arg) pure nothrow @nogc
{
    return _fabsImpl(arg);
}

double fabs(double arg) pure nothrow @nogc
{
    return _fabsImpl(arg);
}

// Since C99
real fabsl(real arg) pure nothrow @nogc
{
    return _fabsImpl(arg);
}

/*
// TODO
_Decimal32 fabsd32(_Decimal32 arg);
_Decimal64 fabsd64(_Decimal64 arg);
_Decimal128 fabsd128(_Decimal128 arg);
*/

/*
 * Computes both the quotient (the member quot) and the remainder (the member rem)
 * of the division of the numerator x by the denominator y.
 */
div_t div(c_int x, c_int y) pure nothrow @nogc
{
    return div_t(x / y, x % y);
}

ldiv_t ldiv(c_long x, c_long y) pure nothrow @nogc
{
    return ldiv_t(x / y, x % y);
}

// Since C99
lldiv_t lldiv(c_longlong x, c_longlong y) pure nothrow @nogc
{
    return lldiv_t(x / y, x % y);
}

// Since C99
imaxdiv_t imaxdiv(intmax_t x, intmax_t y) pure nothrow @nogc
{
    return imaxdiv_t(x / y, x % y);
}

/*
 * Computes the floating-point remainder of the division operation x / y.
 */
// since C99
float fmodf(float x, float y) pure nothrow @nogc
{
    return _fmodImpl(x, y);
}

double fmod(double x, double y) pure nothrow @nogc
{
    return _fmodImpl(x, y);
}

// TODO
//real fmodl(real x, real y);

/*
 *  Computes the IEEE remainder of the floating-point division operation x / y.
 */
// since C99
float remainderf(float x, float y) pure nothrow @nogc
{
    return _remquoImpl(x, y, null);
}

// since C99
double remainder(double x, double y) pure nothrow @nogc
{
    return _remquoImpl(x, y, null);
}

// TODO
//real remainderl(real x, real y);

/*
 * Computes the floating-point remainder of the division operation x/y as the `remainder` function does.
 * Additionally, the sign and at least the three of the last bits of x/y will be stored in quo,
 * sufficient to determine the octant of the result within a period.
 */
// since C99
float remquof(float x, float y, c_int* quo) pure nothrow @nogc
{
    return _remquoImpl(x, y, quo);
}

// since C99
double remquo(double x, double y, c_int* quo) pure nothrow @nogc
{
    return _remquoImpl(x, y, quo);
}

// TODO
//real remquol(real x, real y, int *quo) pure nothrow @nogc

/*
 * Computes (x * y) + z.
 * These are currently equivalent to (x * y) + z.
 */
double fma(double x, double y, double z) pure nothrow @nogc
{
    return _fmaImpl(x, y, z);
}

float fmaf(float x, float y, float z) pure nothrow @nogc
{
    return _fmaImpl(x, y, z);
}

real fmal(real x, real y, real z) pure nothrow @nogc
{
    return _fmaImpl(x, y, z);
}

/*
 * Returns the larger of two floating-point arguments,
 * treating NaNs as missing data (between a NaN and a numeric value,
 * the numeric value is chosen).
 */
float fmaxf(float x, float y) pure nothrow @nogc
{
    return _fmaxImpl(x, y);
}

double fmax(double x, double y) pure nothrow @nogc
{
    return _fmaxImpl(x, y);
}

real fmaxl(real x, real y) pure nothrow @nogc
{
    return _fmaxImpl(x, y);
}

/*
 * Composes a floating-point value with the magnitude of x and the sign of y.
 */
float copysignf(float x, float y) pure nothrow @nogc
{
    return _copysignImpl(x, y);
}

double copysign(double x, double y) pure nothrow @nogc
{
    return _copysignImpl(x, y);
}

real copysignl(real x, real y) pure nothrow @nogc
{
    return _copysignImpl(x, y);
}

alias signbit = ulib.math.base.signbit;
