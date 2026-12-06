cd /home

for A in $*
    if "$A" == gfx echo "Starting the graphics server..."
    if "$A" == gfx run gfxd &
done

run sysbroker &
run desktop &
