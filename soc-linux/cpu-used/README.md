# Copy of the core used by the Linux SoC

This is the version of `../../cpu/` of 14:57 on 23 December 2026 (with the 16-byte queue, the flags after DIV and IDIV, and POPA). The modules were renamed from `m386` to `t386` afterwards. The original is that folder, and the files here are not edited. To change something, edit it in `../../cpu/`, replace this copy, and run `../sim/run_boot.sh` and `../pnr/` again.

| Path | Contents |
|---|---|
| `*.v` | The ten modules of `../../cpu/rtl/`. The top is `t386` (25-bit physical address, no LOCK output) |
| `urom.hex`, `drom.hex` | Microcode made with `python3 ucode/uasmc.py ucode/t386.uasm --rtl rtl -o <folder>`. 2,000 words |
| `MD5SUMS` | md5 sums of the files above. Check them with `md5sum -c MD5SUMS` |

The DOS machine does not use this copy. Its scripts take the core from `../../cpu/`.
