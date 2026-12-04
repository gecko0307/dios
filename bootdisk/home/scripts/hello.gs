// Run with: gs hello.gs
func fib(n)
{
    if n < 2
        return n;
    return fib(n - 1) + fib(n - 2);
}

let i = 0;
while i < 10
{
    io.writeln("fib(", i, ") = ", fib(i));
    i += 1;
}

let words = ["DIOS", "runs", "GScript"];
print words;
print string(3.5) ~ "!";
print chr(65);
print string.format("%0 and %1", "one", 2);
print 2 ^^ 10;
print time.datetime(time.now()).year;
