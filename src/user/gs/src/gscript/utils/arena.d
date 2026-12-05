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

module gscript.utils.arena;

import ulib.sys.dios;
import ulib.libc.string;

/**
 * Region-based memory allocator.
 *
 * An Arena takes memory from the heap in large blocks and hands it out in small pieces. Single
 * pieces are never freed: everything is returned at once by reset() (the blocks are kept for
 * reuse) or release() (the blocks are given back to the heap). This makes it a good home for
 * many small objects that live and die together, such as the syntax tree of a program or the
 * strings of a script.
 *
 * An Arena does not need an initializer, but it is a value that points to its own blocks:
 * do not copy it, keep it in one place and pass pointers.
 *
 * Out of memory is fatal here: allocate() and the helpers that use it print a message and end
 * the program, so they never return null.
 *
 * Finalizers: a function can be registered with addFinalizer(). It is called (in reverse order of
 * registration) with its pointer when the arena is reset or released. Use it for objects that own
 * something outside of the arena.
 */

alias ArenaFinalizer = void function(void*);

struct ArenaBlock
{
    ubyte* data;
    size_t size;
    size_t offset;
}

struct ArenaFinalizerEntry
{
    ArenaFinalizer fn;
    void* ptr;
}

/// Prints a message and ends the program. Used when memory runs out.
void outOfMemory()
{
    enum string msg = "fatal: out of memory\n";
    uwrite(msg.ptr, msg.length);
    uexit(1);
    for (;;) {}
}

struct Arena
{
    ArenaBlock* blocks;
    size_t numBlocks;
    size_t capBlocks;
    size_t current;           // index of the block that is allocated from first
    size_t blockSize;         // size of a new block (it can be bigger for a big allocation)
    ArenaFinalizerEntry* finalizers;
    size_t numFinalizers;
    size_t capFinalizers;
    size_t lastBlock;         // block of the last allocation (valid if lastSize > 0)
    size_t lastSize;

    /// Sets the size of blocks. Must be called before the first allocation (or after release()).
    void setBlockSize(size_t size)
    {
        blockSize = size < 256 ? 256 : size;
    }

    private bool addBlock(size_t size)
    {
        if (numBlocks == capBlocks)
        {
            size_t newCap = capBlocks == 0 ? 8 : capBlocks * 2;
            ArenaBlock* nb = cast(ArenaBlock*)urealloc(blocks, newCap * ArenaBlock.sizeof);
            if (nb is null)
                return false;
            blocks = nb;
            capBlocks = newCap;
        }
        ubyte* mem = cast(ubyte*)umalloc(size);
        if (mem is null)
            return false;
        blocks[numBlocks].data = mem;
        blocks[numBlocks].size = size;
        blocks[numBlocks].offset = 0;
        numBlocks++;
        return true;
    }

    /// Allocates size bytes (not cleared). Never returns null.
    void* allocate(size_t size, size_t alignment = 8)
    {
        if (size == 0)
            size = 1;
        if (alignment == 0)
            alignment = 1;
        if (blockSize == 0)
            blockSize = 4096;

        // Fast path: the current block
        if (numBlocks > 0)
        {
            ArenaBlock* b = &blocks[current];
            size_t base = cast(size_t)b.data;
            size_t at = (base + b.offset + alignment - 1) & ~(alignment - 1);
            size_t off = at - base;
            if (off + size <= b.size)
            {
                b.offset = off + size;
                lastBlock = current;
                lastSize = size;
                return cast(void*)at;
            }

            // Look for another block with enough room (after reset(), or after a big allocation)
            for (size_t i = 0; i < numBlocks; i++)
            {
                b = &blocks[i];
                base = cast(size_t)b.data;
                at = (base + b.offset + alignment - 1) & ~(alignment - 1);
                off = at - base;
                if (off + size <= b.size)
                {
                    current = i;
                    b.offset = off + size;
                    lastBlock = i;
                    lastSize = size;
                    return cast(void*)at;
                }
            }
        }

        // A new block
        size_t want = size + alignment;
        if (want < blockSize)
            want = blockSize;
        if (!addBlock(want))
            outOfMemory();
        current = numBlocks - 1;
        ArenaBlock* nb = &blocks[current];
        size_t nbase = cast(size_t)nb.data;
        size_t nat = (nbase + alignment - 1) & ~(alignment - 1);
        nb.offset = (nat - nbase) + size;
        lastBlock = current;
        lastSize = size;
        return cast(void*)nat;
    }

    /// Shrinks the last allocation to newSize bytes, giving the rest back (if it is still the last one).
    void shrinkLastAllocation(size_t newSize)
    {
        if (lastSize > 0 && newSize <= lastSize)
        {
            blocks[lastBlock].offset -= (lastSize - newSize);
            lastSize = newSize;
        }
    }

    /// Allocates a T, set to T.init.
    T* create(T)()
    {
        T* p = cast(T*)allocate(T.sizeof, T.alignof);
        *p = T.init;
        return p;
    }

    /// Allocates an array of n elements of T, each set to T.init.
    T[] createArray(T)(size_t n)
    {
        if (n == 0)
            return null;
        T* p = cast(T*)allocate(n * T.sizeof, T.alignof);
        for (size_t i = 0; i < n; i++)
            p[i] = T.init;
        return p[0 .. n];
    }

    /// Allocates a string of len characters, plus a zero byte after them (for C functions). The characters are not set.
    char[] allocateString(size_t len)
    {
        char* p = cast(char*)allocate(len + 1, 1);
        p[len] = 0;
        return p[0 .. len];
    }

    /// Copies a string into the arena (with a terminating zero byte).
    string store(const(char)[] str)
    {
        char[] space = allocateString(str.length);
        if (str.length > 0)
            memcpy(space.ptr, str.ptr, str.length);
        return cast(string)space;
    }

    /// Registers a function that is called with ptr when the arena is reset or released.
    void addFinalizer(ArenaFinalizer fn, void* ptr)
    {
        if (numFinalizers == capFinalizers)
        {
            size_t newCap = capFinalizers == 0 ? 16 : capFinalizers * 2;
            ArenaFinalizerEntry* nf = cast(ArenaFinalizerEntry*)urealloc(finalizers, newCap * ArenaFinalizerEntry.sizeof);
            if (nf is null)
                outOfMemory();
            finalizers = nf;
            capFinalizers = newCap;
        }
        finalizers[numFinalizers].fn = fn;
        finalizers[numFinalizers].ptr = ptr;
        numFinalizers++;
    }

    private void runFinalizers()
    {
        // A finalizer may register another one: go on until none is left
        while (numFinalizers > 0)
        {
            numFinalizers--;
            ArenaFinalizerEntry e = finalizers[numFinalizers];
            e.fn(e.ptr);
        }
    }

    /// Forgets everything that was allocated, keeping the blocks for reuse.
    void reset()
    {
        runFinalizers();
        for (size_t i = 0; i < numBlocks; i++)
            blocks[i].offset = 0;
        current = 0;
        lastSize = 0;
    }

    /// Gives all the memory back to the heap. The arena can be used again afterwards.
    void release()
    {
        runFinalizers();
        for (size_t i = 0; i < numBlocks; i++)
            ufree(blocks[i].data);
        if (blocks !is null)
            ufree(blocks);
        if (finalizers !is null)
            ufree(finalizers);
        blocks = null;
        numBlocks = 0;
        capBlocks = 0;
        finalizers = null;
        numFinalizers = 0;
        capFinalizers = 0;
        current = 0;
        lastSize = 0;
    }
}
