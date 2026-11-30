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

enum FP_NAN = 0;       // not a number
enum FP_INFINITE = 1;  // +infinity / -infinity
enum FP_ZERO = 2;      // +0.0 / -0.0
enum FP_SUBNORMAL = 3; // denormalized number
enum FP_NORMAL = 4;    // normal, finite, non-zero number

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

c_longlong llabs(c_longlong n) pure nothrow @nogc
{
    return _absImpl(n);
}

intmax_t imaxabs(intmax_t n) pure nothrow @nogc
{
    return _absImpl(n);
}

/*
 * Computes the absolute value of a floating-point value arg.
 */
float fabsf(float arg) pure nothrow @nogc
{
    return _fabsImpl(arg);
}

double fabs(double arg) pure nothrow @nogc
{
    return _fabsImpl(arg);
}

real fabsl(real arg) pure nothrow @nogc
{
    return _fabsImpl(arg);
}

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

lldiv_t lldiv(c_longlong x, c_longlong y) pure nothrow @nogc
{
    return lldiv_t(x / y, x % y);
}

imaxdiv_t imaxdiv(intmax_t x, intmax_t y) pure nothrow @nogc
{
    return imaxdiv_t(x / y, x % y);
}

/*
 * Computes the floating-point remainder of the division operation x / y.
 */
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
float remainderf(float x, float y) pure nothrow @nogc
{
    return _remquoImpl(x, y, null);
}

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
float remquof(float x, float y, c_int* quo) pure nothrow @nogc
{
    return _remquoImpl(x, y, quo);
}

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
 * Returns the smaller of two floating-point arguments,
 * treating NaNs as missing data (between a NaN and a numeric value,
 * the numeric value is chosen).
 */
float fminf(float x, float y) pure nothrow @nogc
{
    return _fminImpl(x, y);
}

double fmin(double x, double y) pure nothrow @nogc
{
    return _fminImpl(x, y);
}

real fminl(real x, real y) pure nothrow @nogc
{
    return _fminImpl(x, y);
}

/*
 * Returns the positive difference between x and y:
 * if x > y, returns x-y, otherwise (if x <= y), returns +0.
 */
float fdimf(float x, float y) pure nothrow @nogc
{
    return _fdimImpl(x, y);
}

double fdim(double x, double y) pure nothrow @nogc
{
    return _fdimImpl(x, y);
}

real fdiml(real x, real y) pure nothrow @nogc
{
    return _fdimImpl(x, y);
}

// TODO
//float nanf(const(char)* arg)
//double nan(const(char)* arg)
//real nanl(const(char)* arg)

// TODO
//float expf(float arg)
//double exp(double arg)
//real expl(real arg)

// TODO
//float exp2f(float n)
//double exp2(double n)
//real exp2l(real n)

//TODO
//float expm1f(float arg)
//double expm1(double arg)
//real expm1l(real arg)

//TODO
//float logf(float arg)
//double log(double arg)
//real logl(real arg)

//TODO
//float log2f(float arg)
//double log2(double arg)
//real log2l(real arg)

//TODO
//float log10f(float arg)
//double log10(double arg)
//real log10l(real arg)

//TODO
//float log1pf(float arg)
//double log1p(double arg)
//real log1pl(real arg)

//TODO
//c_int ilogbf(float arg)
//c_int ilogb(double arg)
//c_int ilogbl(real arg)

//TODO
//float logbf(float arg)
//double logb(double arg)
//real logbl(real arg)

/*
 * Computes square root of arg.
 */
float sqrtf(float arg) pure nothrow @nogc
{
    return _sqrtImpl(arg);
}

double sqrt(double arg) pure nothrow @nogc
{
    return _sqrtImpl(arg);
}

// TODO
//real sqrtl(real arg) pure nothrow @nogc

/*
 * Computes the cube root of arg.
 */
float cbrtf(float arg) pure nothrow @nogc
{
    return _cbrtImpl(arg);
}

double cbrt(double arg) pure nothrow @nogc
{
    return _cbrtImpl(arg);
}

// TODO
//real cbrtl(real arg) pure nothrow @nogc

/*
 * Computes square root of the sum of the squares of x and y.
 */
float hypotf(float x, float y) pure nothrow @nogc
{
    return _hypotImpl(x, y);
}

double hypot(double x, double y) pure nothrow @nogc
{
    return _hypotImpl(x, y);
}

// TODO
//real hypotl(real x, real y) pure nothrow @nogc

// TODO
//float powf(float base, float exponent)
//double pow(double base, double exponent)
//real powl(real base, real exponent)

/*
 * Computes the sine of arg (measured in radians).
 */
float sinf(float arg) pure nothrow @nogc
{
    return _sinImpl(arg);
}

double sin(double arg) pure nothrow @nogc
{
    return _sinImpl(arg);
}

// WARNING: maximum precision is double
real sinl(real arg) pure nothrow @nogc
{
    return _sinImpl(arg);
}

/*
 * Computes the cosine of arg (measured in radians).
 */
float cosf(float arg) pure nothrow @nogc
{
    return _cosImpl(arg);
}

double cos(double arg) pure nothrow @nogc
{
    return _cosImpl(arg);
}

// WARNING: maximum precision is double
real cosl(real arg) pure nothrow @nogc
{
    return _cosImpl(arg);
}

/*
 * Computes the tangent of arg (measured in radians).
 */
float tanf(float arg) pure nothrow @nogc
{
    return _tanImpl(arg);
}

double tan(double arg) pure nothrow @nogc
{
    return _tanImpl(arg);
}

// WARNING: maximum precision is double
real tanl(real arg) pure nothrow @nogc
{
    return _tanImpl(arg);
}

/*
 * Computes the principal values of the arc sine of arg.
 */
float asinf(float arg) pure nothrow @nogc
{
    return _asinImpl(arg);
}

double asin(double arg) pure nothrow @nogc
{
    return _asinImpl(arg);
}

// TODO
//real asinl(real arg) pure nothrow @nogc

/*
 * Computes the principal values of the arc cosine of arg.
 */
float acosf(float arg) pure nothrow @nogc
{
    return _acosImpl(arg);
}

double acos(double arg) pure nothrow @nogc
{
    return _acosImpl(arg);
}

// TODO
//real acosl(real arg) pure nothrow @nogc

/*
 * Computes the principal value of the arc tangent of arg.
 */
float atanf(float arg) pure nothrow @nogc
{
    return _atanImpl(arg);
}

double atan(double arg) pure nothrow @nogc
{
    return _atanImpl(arg);
}

// TODO
//real atanl(real arg) pure nothrow @nogc

/*
 * Computes the arc tangent of y / x using the signs of arguments to determine the correct quadrant.
 */
float atan2f(float y, float x) pure nothrow @nogc
{
    return _atan2Impl(y, x);
}

double atan2(double y, double x) pure nothrow @nogc
{
    return _atan2Impl(y, x);
}

// TODO
//real atan2l(real y, real x) pure nothrow @nogc

// TODO
//float sinhf(float arg)
//double sinh(double arg)
//real sinhl(real arg)

// TODO
//float coshf(float arg)
//double cosh(double arg)
//real coshl(real arg)

// TODO
//float tanhf(float arg)
//double tanh(double arg)
//real tanhl(real arg)

// TODO
//float asinhf(float arg)
//double asinh(double arg)
//real asinhl(real arg)

// TODO
//float acoshf(float arg)
//double acosh(double arg)
//real acoshl(real arg)

// TODO
//float atanhf(float arg)
//double atanh(double arg)
//real atanhl(real arg)

// TODO
//float erff(float arg)
//double erf(double arg)
//real erfl(real arg)

// TODO
//float erfcf(float arg)
//double erfc(double arg)
//real erfcl(real arg)

// TODO
//float lgammaf(float arg)
//double lgamma(double arg)
//real lgammal(real arg)

// TODO
//float tgammaf(float arg)
//double tgamma(double arg)
//real tgammal(real arg)

/*
 * Computes the smallest integer value not less than arg.
 */
float ceilf(float arg) pure nothrow @nogc
{
    return _ceilImpl(arg);
}

double ceil(double arg) pure nothrow @nogc
{
    return _ceilImpl(arg);
}

real ceill(real arg) pure nothrow @nogc
{
    return _ceilImpl(arg);
}

/*
 * Computes the largest integer value not greater than arg.
 */
float floorf(float arg) pure nothrow @nogc
{
    return _floorImpl(arg);
}

double floor(double arg) pure nothrow @nogc
{
    return _floorImpl(arg);
}

real floorl(real arg) pure nothrow @nogc
{
    return _floorImpl(arg);
}

/*
 * Computes the nearest integer not greater in magnitude than arg.
 */
float truncf(float arg) pure nothrow @nogc
{
    return _truncImpl(arg);
}

double trunc(double arg) pure nothrow @nogc
{
    return _truncImpl(arg);
}

real truncl(real arg) pure nothrow @nogc
{
    return _truncImpl(arg);
}

/*
 * Computes the nearest integer value to arg.
 */
float roundf(float arg) pure nothrow @nogc
{
    return _roundImpl(arg);
}

double round(double arg) pure nothrow @nogc
{
    return _roundImpl(arg);
}

real roundl(real arg) pure nothrow @nogc
{
    return _roundImpl(arg);
}

c_long lroundf(float arg) pure nothrow @nogc
{
    return cast(c_long)_roundImpl(arg);
}

c_long lround(double arg) pure nothrow @nogc
{
    return cast(c_long)_roundImpl(arg);
}

c_long lroundl(real arg) pure nothrow @nogc
{
    return cast(c_long)_roundImpl(arg);
}

c_longlong llroundf(float arg) pure nothrow @nogc
{
    return cast(c_longlong)_roundImpl(arg);
}

c_longlong llround(float arg) pure nothrow @nogc
{
    return cast(c_longlong)_roundImpl(arg);
}

c_longlong llroundl(real arg) pure nothrow @nogc
{
    return cast(c_longlong)_roundImpl(arg);
}

/*
 * Rounds the floating-point argument arg to an integer value,
 * using the current rounding mode.
 */
float nearbyintf(float arg) pure nothrow @nogc
{
    return _rintImpl(arg);
}

double nearbyint(double arg) pure nothrow @nogc
{
    return _rintImpl(arg);
}

real nearbyintl(real arg) pure nothrow @nogc
{
    return _rintImpl(arg);
}

/*
 * Rounds the floating-point argument arg to an integer value,
 * using the current rounding mode.
 */
float rintf(float arg) pure nothrow @nogc
{
    return _rintImpl(arg);
}

double rint(double arg) pure nothrow @nogc
{
    return _rintImpl(arg);
}

real rintl(real arg) pure nothrow @nogc
{
    return _rintImpl(arg);
}

// TODO
//float frexpf(float arg, c_int* exp)
//double frexp(double arg, c_int* exp)
//real frexpl(real arg, c_int* exp)

// TODO
//float ldexpf(float arg, int exp)
//double ldexp(double arg, int exp)
//real ldexpl(real arg, int exp)

/*
 * Decomposes given floating-point value arg into integral and fractional parts,
 * each having the same type and sign as arg. The integral part is stored
 * in the object pointed to by iptr.
 */
float modff(float arg, float* iptr) pure nothrow @nogc
{
    return _modfImpl(arg, iptr);
}

double modf(double arg, double* iptr) pure nothrow @nogc
{
    return _modfImpl(arg, iptr);
}

real modfl(real arg, real* iptr) pure nothrow @nogc
{
    return _modfImpl(arg, iptr);
}

// TODO
//float scalbnf(float arg, int exp)
//double scalbn(double arg, int exp)
//real scalbnl(real arg, int exp)

// TODO
//float scalblnf(float arg, long exp)
//double scalbln(double arg, long exp)
//real scalblnl(real arg, long exp)

// TODO
//float nextafterf(float from, float to)
//double nextafter(double from, double to)
//real nextafterl(real from, real to)

// TODO
//float nexttowardf(float from, real to)
//double nexttoward(double from, real to)
//real nexttowardl(real from, real to)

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

pragma(inline, true)
auto fpclassify(T)(T x) @nogc nothrow
{
    if (isNaN(x))        return FP_NAN;
    if (isInfinity(x))   return FP_INFINITE;
    if (x == cast(T)0.0) return FP_ZERO;
    if (isSubnormal(x))  return FP_SUBNORMAL;
    return FP_NORMAL;
}

alias isfinite = ulib.math.ieee.isFinite;
alias isinf = ulib.math.ieee.isInfinity;
alias isnan = ulib.math.ieee.isNaN;

pragma(inline, true)
bool isnormal(T)(T x) @nogc nothrow
{
    return fpclassify(x) == FP_NORMAL;
}

alias signbit = ulib.math.base.signbit;
