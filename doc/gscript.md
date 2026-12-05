# GScript Scripting Language

DIOS provides a port of [GScript3](https://github.com/gecko0307/gscript3), a concurrent dynamically-typed scripting language. The port is currently feature-limited, but all language capabilities and the standard library are fully supported.

GScript3 interpreter is available as `/bin/gs.elf` program that can be run like this:

```
gs script.gs -- scriptArg1 scriptArg2
```

Example script:

```
print "Hello, World!";
```

More examples can be found in `/home/scripts`. See also [GScript3 repository](https://github.com/gecko0307/gscript3) for language usage.
