#!/bin/bash
# games.sh <folder>   the games seen in ../result/, laid out for mkdisk.sh, from the packages of "get_freedos.sh games".
# Boom gets the one byte that lets it start on a real 386 (tools/boom386.py) and the 96-tic demo that was timed (tools/short.lmp, recorded for this test).
set -e; H="$(cd "$(dirname "$0")" && pwd)"; FD=${FD:-$HOME/freedos}; O=$1; mkdir -p "$O"
for g in boom flpybird vitetris; do u=$(echo $g | tr a-z A-Z); cp -r "$FD/$g/GAMES/$u" "$O/"; done
python3 -I "$H/tools/boom386.py" "$FD/boom/GAMES/BOOM/BOOM.EXE" "$O/BOOM/BOOM.EXE"; cp "$H/tools/short.lmp" "$O/BOOM/SHORT.LMP"; ls "$O"
