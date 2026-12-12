cd /home

for A in $*
    if "$A" == gfx echo "Starting the graphics server..."
    if "$A" == gfx run -l1 gfxd &
    if "$A" == gfx echo "Starting the desktop manager..."
    if "$A" == gfx run -l0 desktop &
done

echo "Starting the system broker..."
run -l1 sysbroker &
