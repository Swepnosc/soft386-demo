@echo off
rem FILES.BAT: file work for tests/files.sh, which then checks the card image on the host
md \T
copy \COMMAND.COM \T\A.COM
copy /b \T\A.COM+\KERNEL.SYS \T\B.BIN
echo hello from the m386 > \T\H.TXT
type \T\H.TXT
xcopy \FDOS \T\F /S /I
ren \T\H.TXT HELLO.TXT
copy \T\B.BIN \T\C.BIN
del \T\B.BIN
copy /b \T\C.BIN+\T\C.BIN \T\D.BIN
del \T\C.BIN
dir \T
echo FILES DONE
