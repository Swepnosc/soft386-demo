#!/bin/bash
# Borrowed RTL, at the commits used here. opl2_fpga (LGPL-3.0) goes into the machine. tang20k-pcxt (GPL-3.0) is what dvga is
# compared with, and its rtl/hdmi (hdl-util/hdmi, MIT or Apache-2.0, with a wrapper) is used only by the build with HDMI sound.
. "$(dirname "$0")/env.sh"; mkdir -p "$EXT"; cd "$EXT"
get() { [ -d "$1" ] || git clone -q "$2" "$1"; git -C "$1" checkout -q "$3"; }
get opl2_fpga https://github.com/gtaylormb/opl2_fpga e1abf4b83052be781d74b2e3e4c76bc641d7328e
get tang20k-pcxt https://github.com/the-parts-bin/tang20k-pcxt f88b16cbeacccee308bc4056812bae0eab59a1f5
