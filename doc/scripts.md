# Kernel Shell Scripts

DIOS includes a very simple shell script interpreter (nowhere near as powerful as Bash) to run commands and programs in batch. Script are files with *.ss extension which was chosen to differentiate them from Unix shell scripts (*.sh).

Each command should be on a separate line. A script waits for a foreground program to finish. `Ctrl+C` kills the program and aborts the script.

## Arguments

- `$0` - script name
- `$1`, `$2`, `$3`... - positional arguments
- `$*` - arguments list (can be used in loops)

## User Prompt

```
read NAME "What is your name?"
echo "Hello, ${NAME}!"
```

```
confirm -d n "Are you sure?"
```

## Conditional Execution

One-line `if`:

```
if "$1" == "foo" echo "bar"
if "$2" !startswith "-" exit
```

`if/else` blocks:

```
if "$X" == "a"
    echo first
elif "$X" == "b"
    echo second
else
    echo other
fi
```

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

## Command Status

Every finished command, program or script has a status (exit code for programs). 0 is "success", 2 is "bad usage", 127 is "no such command", 130 is `Ctrl+C`, and 1 is any other failure. A script's own status is its last command's.

Scripts can read the status of the last command as `$?`:

```
if "$?" != 0 ...
```

A special command `set -e` makes a script stop at the first failing command, and `set +e` turns that off. This behaviour is off by default.
