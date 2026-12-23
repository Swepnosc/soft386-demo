# Paths used by the scripts here. Override any of them from the environment.
#   PYO   python that has pyosys (pip install pyosys)            NPNR  nextpnr-himbaechel for Gowin (yowasp works)
#   EXT   where get_ext.sh put the borrowed RTL                  OUT   where results go (not in this folder)
H="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; PYO=${PYO:-python3}; NPNR=${NPNR:-yowasp-nextpnr-himbaechel-gowin}; EXT=${EXT:-$HOME/dos-ext}; OUT=${OUT:-$HOME/dos-out}; mkdir -p "$OUT"
CORE=${CORE:-$H/../cpu}; PERIPH=${PERIPH:-$H/../soc-linux/rtl/periph.v}   # the core's folder (rtl/, ucode/) and the 8259 and 16450 of the Linux machine
core_v() { ls "$CORE"/rtl/*.v | tr '\n' ' '; }                       # every module of the core; the results here are for the files in core.md5
core_hex() { python3 -B "$CORE/ucode/uasmc.py" "$CORE/ucode/t386.uasm" -o ucode.d > ucode.log 2>&1 && cp ucode.d/{urom,drom}.hex . || { tail -5 ucode.log; return 1; }; }   # assembles the microcode into the current folder
ys() { $PYO -I -c 'import sys
from pyosys import libyosys as y
d=y.Design()
for l in open(sys.argv[1]):
    l=l.strip()
    if l and l[0]!="#": y.run_pass(l,d)' "$1" > "${1%.ys}.log" 2>&1 || { grep -i -m3 error "${1%.ys}.log"; return 1; }; }
SL="--threads 1 --allow-use-before-declare --error-limit=0 --ignore-assertions -DSYNTHESIS -Wno-duplicate-definition"
opl_files() { O=$EXT/opl2_fpga/fpga/modules; echo "-I$O/top_level/pkg $O/top_level/pkg/opl2_pkg.sv $(find "$O" -name '*.sv' -path '*/src/*' ! -path '*i2s*' | sort | tr '\n' ' ') $O/misc/src/afifo.v"; }
cxr() { echo "$($PYO -c 'import pyosys,os;print(os.path.dirname(pyosys.__file__))')/share/include/backends/cxxrtl/runtime"; }
