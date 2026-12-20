cd /home

for A in $*
    if "$A" == "audio"
        echo "Starting the audio server..."
        run -l1 sysaudio &
    fi
done

for A in $*
    if "$A" == "gfx"
        echo "Starting the graphics server..."
        run -l1 gfxd &
        echo "Starting the desktop manager..."
        run -l0 desktop &
    fi
done

echo "Starting the system broker..."
run -l1 sysbroker &
