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

/**
 * Elementary math functions.
 */
module ulib.math.base;

import ulib.sys.dios.cpu;
import ulib.core.traits;
import ulib.math.constants;
public
{
    import ulib.math.ieee;
    
    import ulib.math.impl_signbit;
    import ulib.math.impl_copysign;
    import ulib.math.impl_abs;
    import ulib.math.impl_fabs;
    import ulib.math.impl_fmod;
    import ulib.math.impl_remquo;
    import ulib.math.impl_fma;
    import ulib.math.impl_fmaxmin;
    import ulib.math.impl_fdim;
    import ulib.math.impl_sqrt;
    import ulib.math.impl_cbrt;
    import ulib.math.impl_hypot;
    import ulib.math.impl_trig;
    import ulib.math.impl_trunc;
    import ulib.math.impl_ceil;
    import ulib.math.impl_floor;
    import ulib.math.impl_round;
    import ulib.math.impl_rint;
    import ulib.math.impl_modf;
    import ulib.math.impl_log;
    import ulib.math.impl_ldexp;
    import ulib.math.impl_exp;
}

alias signbit = _signbitImpl;
alias copysign = _copysignImpl;
alias abs = _absImpl;
alias fabs = _fabsImpl;
alias fmod = _fmodImpl;

T remainder(T)(T x, T y) pure nothrow @nogc
    if (isFloatingPoint!T)
{
    return _remquoImpl(x, y, null);
}

alias remquo = _remquoImpl;

pragma(inline, true)
T fma(T)(T x, T y, T z) nothrow @nogc
    if (isFloatingPoint!T)
{
    if (cpuFeatures & SIMD_FMA3)
    {
        static if (is(T == float))
            return _fmafImplSimd(x, y, z);
        else
            return _fmaImplSimd(x, y, z);
    }
    else
        return _fmaImplSoft(x, y, z);
}

alias fmax = _fmaxImpl;
alias fmin = _fminImpl;
alias fdim = _fdimImpl;
alias sqrt = _sqrtImpl;
alias cbrt = _cbrtImpl;
alias hypot = _hypotImpl;
alias sin = _sinImpl;
alias cos = _cosImpl;
alias tan = _tanImpl;
alias asin = _asinImpl;
alias acos = _acosImpl;
alias atan = _atanImpl;
alias atan2 = _atan2Impl;
alias trunc = _truncImpl;
alias ceil = _ceilImpl;
alias floor = _floorImpl;
alias trunc = _truncImpl;
alias round = _roundImpl;
alias nearbyint = _rintImpl;
alias rint = _rintImpl;
alias modf = _modfImpl;
alias log = _logImpl;
alias log2 = _log2Impl;
alias log10 = _log10Impl;
alias ldexp = _ldexpImpl;
alias exp = _expImpl;
alias exp2 = _exp2Impl;
