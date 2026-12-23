#!/bin/bash
# get_freedos.sh [games]   fetches the FreeDOS packages used on the disk, at the commits tested, into ${FD:-$HOME/freedos}.
# From the FreeDOS project's own GitLab group. Each package holds its licence and its source. With "games" also four free games.
set -e; FD=${FD:-$HOME/freedos}; mkdir -p "$FD"; cd "$FD"
get() { [ -d "$2" ] || git clone -q "https://gitlab.com/FreeDOS/$1/$2.git" "$2"; git -C "$2" checkout -q "$3"; echo "$2 $(git -C "$2" rev-parse --short HEAD)  $4"; }
get base kernel  001a5b6fcb9bcf26d6893a3a91c4b54b5ed8151f "FreeDOS kernel 2043, GPL-2.0"
get base freecom f8e432bda4f63282b8a172df0fb4c547d1edfae3 "FreeCOM 0.86a, GPL-2.0"
get base himemx  d5c3344b134aba35e5afcfa09758767c8d34e22c "HimemX 3.39, GPL and Artistic, parts public domain"
get base jemm    a14c35072cf977f5fee7ee0724d5ceeb0474348b "Jemm 5.87 (UMBM, JEMM386), Artistic, UMBM public domain"
get base mem     9018cf20ae50c77921e475e1cef426b5691f3e1d "MEM 1.12, GPL-2.0"
get base debug   663607c4cce0860828727ad1f04355ce079c65d6 "DEBUG 2.51, MIT"
get base xcopy   17ac1cb3f65d5323364005ea6b75688bb19a2b64 "XCOPY 1.8b, GPL-2.0"
[ "$1" = games ] || exit 0
get games boom     1645bf09322dd55f5f8e97e4e73ceda9fd0423e8 "Boom 2.02, GPL-2.0, with the Freedoom 0.8-beta1 data, BSD"
get games flpybird 0a3fc4df59c503385f60065971560cd3ce2357d2 "Floppy Bird 1.0, MIT"
get games vitetris 2cdd8485721a27ac617df969e569180a19bf597e "Vitetris 0.55, BSD-2-Clause"
get games zmiy     14df7ef4f745b5df73754d15f3d6fd7b6dcd3bab "zmiy 0.85.2, BSD-2-Clause"
