#!/bin/bash
# sst.sh <dir with MOO.gz> [max tests per file]: run the whole suite on 4 cores, summary of failing files
S=$1; M=${2:-4294967295}; cd "$(dirname "$0")/../build"; rm -f sst.out.*
ls $S/v1_ex_real_mode/*.MOO.gz | awk '{print > ("sst.lst." NR%4)}'
python3 -I ../sim/sstmask.py $S > sst.masks
for i in 0 1 2 3; do ./sst -k sst.masks -v 1 -m $M -r $S/revocation_list.txt $(cat sst.lst.$i) > sst.out.$i & done; wait
cat sst.out.* | grep -c "FAIL"; cat sst.out.* | grep TOTAL | awk '{p+=$2; n+=$5; s+=$6} END{print p, "of", n+0, "passed, skipped", s}'
