cd /home

echo "Starting the system broker..."
run sysbroker &

for A in $*
    if "$A" == gfx echo "Starting the graphics server..."
    if "$A" == gfx run gfxd &
    if "$A" == gfx echo "Starting the desktop manager..."
    if "$A" == gfx run desktop &
done
