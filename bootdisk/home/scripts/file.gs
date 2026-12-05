macro io = global.io;
macro time = global.time;

const filename = args[1];

if io.fileExists(filename)
{
    const input = io.readFile(filename);
    
    const t = time.datetime(io.fileModificationTime(filename));
    
    io.writeln("Year: ", t.year);
    io.writeln("Month: ", t.month);
    io.writeln("Day: ", t.day);
    io.writeln("Time: ", t.hour, ":", t.minute, ":", t.second);
}
else
    io.writeln("No such file");