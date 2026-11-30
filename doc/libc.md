# C Standard Library

ulib partially implements C99 standard library functions.

## Implemented functions

### Math

```c
c_int abs(c_int n)
c_long labs(c_long n)
c_longlong llabs(c_longlong n)
intmax_t imaxabs(intmax_t n)

float fabsf(float arg)
double fabs(double arg)
real fabsl(real arg)

div_t div(c_int x, c_int y)
ldiv_t ldiv(c_long x, c_long y)
lldiv_t lldiv(c_longlong x, c_longlong y)
imaxdiv_t imaxdiv(intmax_t x, intmax_t y)

float fmodf(float x, float y)
double fmod(double x, double y)

float remainderf(float x, float y)
double remainder(double x, double y)

float remquof(float x, float y, c_int* quo)
double remquo(double x, double y, c_int* quo)

double fma(double x, double y, double z)
float fmaf(float x, float y, float z)
real fmal(real x, real y, real z)

float fmaxf(float x, float y)
double fmax(double x, double y)
real fmaxl(real x, real y)

float fminf(float x, float y)
double fmin(double x, double y)
real fminl(real x, real y)

float fdimf(float x, float y)
double fdim(double x, double y)
real fdiml(real x, real y)

float nanf(const(char)* arg)

float sqrtf(float arg)
double sqrt(double arg)

float cbrtf(float arg)
double cbrt(double arg)

float hypotf(float x, float y)
double hypot(double x, double y)

float sinf(float arg)
double sin(double arg)
real sinl(real arg)

float cosf(float arg)
double cos(double arg)
real cosl(real arg)

float tanf(float arg)
double tan(double arg)
real tanl(real arg)

float asinf(float arg)
double asin(double arg)

float acosf(float arg)
double acos(double arg)

float atanf(float arg)
double atan(double arg)

float atan2f(float y, float x)
double atan2(double y, double x)

float ceilf(float arg)
double ceil(double arg)
real ceill(real arg)

float floorf(float arg)
double floor(double arg)
real floorl(real arg)

float truncf(float arg)
double trunc(double arg)
real truncl(real arg)

float roundf(float arg)
double round(double arg)
real roundl(real arg)

c_long lroundf(float arg)
c_long lround(double arg)
c_long lroundl(real arg)

c_longlong llroundf(float arg)
c_longlong llround(float arg)
c_longlong llroundl(real arg)

float nearbyintf(float arg)
double nearbyint(double arg)
real nearbyintl(real arg)

float rintf(float arg)
double rint(double arg)
real rintl(real arg)

float modff(float arg, float* iptr)
double modf(double arg, double* iptr)
real modfl(real arg, real* iptr)

float copysignf(float x, float y)
double copysign(double x, double y)
real copysignl(real x, real y)

fpclassify(x)
isfinite(x)
isinf(x)
isnan(x)
isnormal(x)
signbit(x)
```
