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
 * Templates that construct tuples of numeric values
 *
 * Copyright: Timur Gafarov 2011-2026.
 * License: $(LINK2 https://boost.org/LICENSE_1_0.txt, Boost License 1.0).
 * Authors: Timur Gafarov
 */
module ulib.core.tuple;

/// Create a tuple
template Tuple(E...)
{
    alias Tuple = E;
}

/// Yields a tuple of integer literals from 0 to stop
template RangeTuple(int stop)
{
    static if (stop <= 0)
        alias RangeTuple = Tuple!();
    else
        alias RangeTuple = Tuple!(RangeTuple!(stop-1), stop-1);
}

/// Yields a tuple of integer literals from start to stop
template RangeTuple(int start, int stop)
{
    static if (stop <= start)
        alias RangeTuple = Tuple!();
    else
        alias RangeTuple = Tuple!(RangeTuple!(start, stop-1), stop-1);
}

/// Yields a tuple of integer literals from start to stop with defined step
template RangeTuple(int start, int stop, int step)
{
    static assert(step != 0, "RangeTuple: step must be != 0");

    static if (step > 0)
    {
        static if (stop <= start)
            alias RangeTuple = Tuple!();
        else
            alias RangeTuple = Tuple!(RangeTuple!(start, stop-step, step), stop-step);
    }
    else
    {
        static if (stop >= start)
            alias RangeTuple = Tuple!();
        else
            alias RangeTuple = Tuple!(RangeTuple!(start, stop-step, step), stop-step);
    }
}
