# Images

The images are not in this repository. The steps in `../README.md` make them; the disk image goes into this folder. These are the ones that the recorded boots used, built on 22 December 2026 and never run on a board:

| File | What it is | Source and licence |
|---|---|---|
| `bzImage-3.2.97-m386` | Linux v3.2.97 (stable), unpatched, `../linux-3.2.97.config`, gcc 4.8.2 | GPL-2.0, https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git tag v3.2.97 |
| `initramfs.gz` | static BusyBox 1.36.1 (commit 1a64f6a, `../bb.frag`) on uClibc-ng (commit 38c156d, `../uclibc.frag`), `../init` | GPL-2.0, LGPL-2.1 |
| `t386-linux-disk.img` | `../bootsect.bin` + the two files above, made with `../mkdisk.py`; belongs at offset 0x100000 of the SPI flash | as above |

If you pass these files on, the GPL asks you to offer the corresponding source: the versions, configurations and build scripts are listed here and in the parent folder.
