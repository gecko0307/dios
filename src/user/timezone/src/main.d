/*
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any means.

IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR
OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.
*/
module main;

import ulib.sys.dios;

enum string TIMEZONE_FILE = "/kernel/timezone.txt";
enum size_t TIMEZONE_FILE_MAX = 16;
enum int MIN_OFFSET_MINUTES = -720;
enum int MAX_OFFSET_MINUTES = 840;

bool parseOffset(string text, int* offset)
{
    if (text.length == 0)
        return false;

    size_t i = 0;
    int sign = 1;
    if (text[i] == '+' || text[i] == '-')
    {
        if (text[i] == '-')
            sign = -1;
        i++;
    }

    int limit = sign < 0 ? -MIN_OFFSET_MINUTES : MAX_OFFSET_MINUTES;
    int value = 0;
    size_t digits = 0;
    while (i < text.length && text[i] >= '0' && text[i] <= '9')
    {
        int digit = text[i] - '0';
        if (value > (limit - digit) / 10)
            return false;
        value = value * 10 + digit;
        digits++;
        i++;
    }
    if (digits == 0 || i != text.length)
        return false;

    *offset = value * sign;
    return true;
}

void printOffset(int offset)
{
    uint magnitude = cast(uint)(offset < 0 ? -offset : offset);
    uint hours = magnitude / 60;
    uint minutes = magnitude % 60;

    uputs("UTC");
    uputc(offset < 0 ? '-' : '+');
    uprintf("%u", hours);
    if (minutes != 0)
    {
        uputc(':');
        if (minutes < 10)
            uputc('0');
        uprintf("%u", minutes);
    }
}

bool readOffset(int* offset)
{
    UStat st;
    int statResult = ustat(TIMEZONE_FILE.ptr, &st);
    if (statResult < 0)
    {
        uperror("timezone", TIMEZONE_FILE.ptr, statResult);
        return false;
    }
    if (st.isDir || st.size == 0 || st.size > TIMEZONE_FILE_MAX)
    {
        uputs("timezone: invalid /kernel/timezone.txt\n");
        return false;
    }

    int fd = uopen(TIMEZONE_FILE.ptr, O_RDONLY);
    if (fd < 0)
    {
        uperror("timezone", TIMEZONE_FILE.ptr, fd);
        return false;
    }

    char[TIMEZONE_FILE_MAX] contents;
    long got = uread(fd, contents.ptr, cast(size_t)st.size);
    int closeResult = uclose(fd);
    if (got < 0)
    {
        uperror("timezone", TIMEZONE_FILE.ptr, cast(int)got);
        return false;
    }
    if (got != cast(long)st.size)
    {
        uputs("timezone: incomplete read of /kernel/timezone.txt\n");
        return false;
    }
    if (closeResult < 0)
    {
        uperror("timezone", TIMEZONE_FILE.ptr, closeResult);
        return false;
    }

    string value = cast(string)contents[0..cast(size_t)got];
    while (value.length > 0 &&
        (value[0] == ' ' || value[0] == '\t' || value[0] == '\r' || value[0] == '\n'))
        value = value[1..$];
    while (value.length > 0 &&
        (value[$ - 1] == ' ' || value[$ - 1] == '\t' || value[$ - 1] == '\r' || value[$ - 1] == '\n'))
        value = value[0..$ - 1];

    if (!parseOffset(value, offset))
    {
        uputs("timezone: invalid offset in /kernel/timezone.txt\n");
        return false;
    }
    return true;
}

bool writeOffset(int offset)
{
    if (uprivGet() < PRIV_ADMIN)
    {
        if (uprivWait(PRIV_ADMIN, -1) != 1)
        {
            uputs("timezone: permission denied");
            return 1;
        }
    }
    
    char[6] contents;
    size_t len = 0;
    uint magnitude = cast(uint)(offset < 0 ? -offset : offset);
    if (offset < 0)
        contents[len++] = '-';

    char[3] digits;
    uint count = 0;
    do
    {
        digits[count++] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    while (magnitude != 0);
    while (count > 0)
        contents[len++] = digits[--count];
    contents[len++] = '\n';

    int fd = uopen(TIMEZONE_FILE.ptr, O_WRONLY | O_CREATE | O_TRUNC);
    if (fd < 0)
    {
        uperror("timezone", TIMEZONE_FILE.ptr, fd);
        return false;
    }

    long written = ufwrite(fd, contents.ptr, len);
    int closeResult = uclose(fd);
    if (written != cast(long)len)
    {
        uperror("timezone", TIMEZONE_FILE.ptr,
            written < 0 ? cast(int)written : FW_ERR_NO_SPACE);
        return false;
    }
    if (closeResult < 0)
    {
        uperror("timezone", TIMEZONE_FILE.ptr, closeResult);
        return false;
    }
    usync();
    return true;
}

int main(string[] args)
{
    if (args.length == 0)
    {
        int offset;
        if (!readOffset(&offset))
            return 1;
        printOffset(offset);
        uputc('\n');
        return 0;
    }

    if (args.length != 2 || args[0] != "set")
    {
        uputs("Usage: timezone [set MINUTES]\n");
        return 1;
    }

    int offset;
    if (!parseOffset(args[1], &offset))
    {
        uputs("timezone: MINUTES must be between -720 and 840\n");
        return 1;
    }
    if (!writeOffset(offset))
        return 1;

    uputs("timezone: saved ");
    printOffset(offset);
    uputs("; reboot to apply\n");
    return 0;
}
