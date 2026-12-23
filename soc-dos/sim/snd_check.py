# snd_check.py <samples from dosim -dma> <output of dosim>: compares every sample of snd.asm with the byte that snd.asm has put at the wanted address
import sys
byte=lambda a: a+3*(a>>8)+7*(a>>16)+0x55&0xFF                             # fill in snd.asm
CASES=[('page 3, one block',                      [0x31235+i for i in range(100)]),
       ('page 12h, above 1 MB',                   [0x1200FE+i for i in range(70)]),
       ('end of a 64 KB page: goes on at its start',[0x50000|(0xFFE1+i&0xFFFF) for i in range(64)]),
       ('one buffer in three blocks',             [0x34002+i for i in range(60)]),
       ('auto-init, ten blocks from 48 bytes',    [0x12FFD0+i%48 for i in range(160)])]
S=[l.split() for l in open(sys.argv[1])]; bad=0; k=0
for name,want in CASES:
    got=S[k:k+len(want)]; k+=len(want); w=[]
    a=sum(int(g[1],16)!=x for g,x in zip(got,want)); b=sum(int(g[2],16)!=byte(x) for g,x in zip(got,want)); p=sum(int(g[3],16)!=((byte(x)^0x80)<<8) for g,x in zip(got,want))
    if len(got)!=len(want): w.append('%d samples of %d'%(len(got),len(want)))
    if a: w.append('%d addresses wrong'%a)
    if b: w.append('%d bytes wrong'%b)
    if p: w.append('%d wrong at the output'%p)
    if w:
        i=next((i for i,(g,x) in enumerate(zip(got,want)) if int(g[1],16)!=x or int(g[2],16)!=byte(x)),None)
        if i is not None: w.append('first: sample %d, %s gave %s, wanted %06X with %02X'%(i,got[i][1],got[i][2],want[i],byte(want[i])))
        bad+=1
    print('%-44s %s'%(name,'FAIL, '+', '.join(w) if w else 'ok, %d samples: address, byte, output'%len(want)))
if len(S)!=k: bad+=1; print('FAIL, %d samples too many'%(len(S)-k))
o=open(sys.argv[2],errors='replace').read(); e='POST EE' in o
if not e: bad+=1
print('%-44s %s'%('counters, status and interrupts as read by the CPU','ok' if e else 'FAIL, last '+([l for l in o.split('\n') if 'POST' in l] or ['nothing'])[-1])); sys.exit(bad!=0)
