# Kernel Shell Scripts

DIOS includes a very simple shell script interpreter (nowhere near as powerful as Bash) to run commands and programs in batch. Script are files with *.ss extension which was chosen to differentiate them from Unix shell scripts (*.sh).

Each command should be on a separate line. A script waits for a foreground program to finish. `Ctrl+C` kills the program and aborts the script.

## Arguments

TODO

## User Prompt

TODO

## Conditional execution

TODO

## For/While Loops

```
for A in $*
    if "$A" == gfx run gfxd &
done

while "$1" != ""
    ...
    shift
done
```
