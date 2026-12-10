# Math

## ulib.math

`ulib.math` package implements some common elementary math functions and IEEE floating-point helpers. All of them are templated and specialize to both single and double precision.

`bool isNaN(T)(T x)`

`int isInfinity(T)(T x)`

`bool signbit(T)(T x)`

`T copysign(T, R)(T mag, R sgn)`

`T abs(T)(T v)`

`T fabs(T)(T x)`

`T fmax(T)(T x, T y)`

`T fmin(T)(T x, T y)`

`T rint(T)(T x)`

`T sqrt(T)(T x)`

`T cbrt(T)(T x)`

`T sin(T)(T x)`

`T cos(T)(T x)`

`T tan(T)(T x)`

`T asin(T)(T x)`

`T acos(T)(T x)`

`T atan(T)(T x)`

`T atan2(T)(T y, T x)`
