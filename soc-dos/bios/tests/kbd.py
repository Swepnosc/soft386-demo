#!/usr/bin/env python3
"""kbd.py <ours|qemu|soc> <part> <out.txt>   presses about 440 key combinations and keeps what INT 16h and the shift flags say.
   ours: QEMU with our BIOS   qemu: QEMU with SeaBIOS   soc: the RTL machine with a PS/2 keyboard model   part 0: INT 16h/10h, part 1: 00h
kbd.py cmp <a.txt> <b.txt>   compares two results"""
import sys, os, json, re, socket, subprocess, tempfile, time
H=os.path.dirname(os.path.abspath(__file__)); O=os.environ.get('OUT',os.path.expanduser('~/dos-out')); OUT=os.environ.get('SIM',O); BIN=os.environ.get('BIN',O+'/bios')   # as env.sh has it
# name here (and in dosim) : name in QEMU
K={c:c for c in 'abcdefghijklmnopqrstuvwxyz1234567890'}
K.update({'`':'grave_accent','-':'minus','=':'equal','[':'bracket_left',']':'bracket_right','\\':'backslash',';':'semicolon',"'":'apostrophe',',':'comma','.':'dot','/':'slash','esc':'esc','enter':'ret','tab':'tab','space':'spc','bksp':'backspace'})
K.update({f'f{i}':f'f{i}' for i in range(1,13)})
K.update(dict(up='up',down='down',left='left',right='right',home='home',end='end',pgup='pgup',pgdn='pgdn',ins='insert',**{'del':'delete'}))
K.update({f'kp{i}':f'kp_{i}' for i in range(10)}); K.update(kpdot='kp_decimal',kpenter='kp_enter',kpslash='kp_divide',kpstar='kp_multiply',kpminus='kp_subtract',kpplus='kp_add')
M=dict(lshift='shift',rshift='shift_r',ctrl='ctrl',rctrl='ctrl_r',alt='alt',ralt='alt_r',caps='caps_lock',num='num_lock',scroll='scroll_lock',prtsc='print',pause='pause')
ALL={**K,**M}
tests=[]
for m in ('','lshift','ctrl','alt'):
    for k in K:
        if m in('ctrl',) and k in('del',): pass
        tests.append(([m] if m else [])+[k])
tests+= [['caps'],['a'],['lshift','a'],['1'],['ctrl','a'],['caps'],['num']]+[[f'kp{i}'] for i in range(10)]+[['kpdot'],['lshift','kp7'],['lshift','kpdot'],['home'],['num'],['scroll'],['scroll'],['rshift','q'],['rctrl','q'],['ralt','q'],['ctrl','alt','a'],['ctrl','lshift','a'],['alt','lshift','a'],['rctrl','ralt','up']]
tests+= [['+alt'],['kp6'],['kp5'],['-alt'],['+alt'],['kp2'],['kp5'],['kp5'],['-alt'],['+alt'],['kp0'],['-alt'],['a'],['ctrl','scroll'],['ctrl','2'],['ctrl','6'],['ctrl','-'],['lshift','ins'],['ins'],['ins']]
if len(sys.argv)>1 and sys.argv[1]=='cmp':
    def rd(f): return [l.rstrip('\n').split('\t') for l in open(f,errors='replace')]
    nz=lambda v: re.sub(r'f(..)([0-9A-F])',lambda m:'f'+m[1]+'%X'%(int(m[2],16)&7),' '.join(sorted(v[0].split())))   # leaves out the Insert state and the order in which the loop saw key and flags
    a,b=rd(sys.argv[2]),rd(sys.argv[3]); d=0
    for x,y in zip(a,b):
        if nz(x[1:])!=nz(y[1:]): d+=1; print(f'{x[0]:18s} {x[1]:42s} {y[1] if x[0]==y[0] else "?? "+y[0]}')
    print(f'{min(len(a),len(b))} combinations, {d} differ'); sys.exit()
who,part,outf=sys.argv[1],int(sys.argv[2]),sys.argv[3]

T=tempfile.mkdtemp(); img=T+'/t.img'; subprocess.check_call(['nasm','-f','bin','-I'+H+'/','-o',img,H+'/kbd.asm'])
d=bytearray(open(img,'rb').read()); d[0x403]=part; d+=bytes(16*63*512*20-len(d)); open(img,'wb').write(d)
res=[]
if who=='soc':
    s=['sleep 90']
    for i,t in enumerate(tests):
        s.append(f'mark #{i}')
        if t[0][0]in'+-' and len(t[0])>1: s.append(f'key {t[0][1:]} '+('down' if t[0][0]=='+' else 'up'))
        else:
            for k in t[:-1]: s.append(f'key {k} down')
            s.append(f'key {t[-1]}')
            for k in t[-2::-1]: s.append(f'key {k} up')
        s+=['keys','sleep 1']
    s+=['mark #end','quit']; open(T+'/s','w').write('\n'.join(s)+'\n')
    open(T+'/fl','wb').write(b'\xff'*0xE0000+open(BIN+'/dosbios.bin','rb').read())
    o=subprocess.run(['./dosim','-rom',BIN+'/bootrom.bin','-flash',T+'/fl','-sd',img,'-ms','60000','-script',T+'/s'],cwd=OUT,stdout=subprocess.PIPE).stdout.decode('latin1')
    o=re.sub(r'POST [0-9A-F]+[^\n]*\n','',o); p=re.split(r'\[ *[\d.]+ ms\] #(\w+)[^\n]*\n',o); g=dict(zip(p[1::2],p[2::2])); res=[' '.join(g.get(str(i),'').split()) for i in range(len(tests))]; print(p[0][-80:],o[-250:],file=sys.stderr)
else:
    x=['-M','pc','-vga','std'] if who=='qemu' else ['-M','isapc','-cpu','486','-vga','std','-bios',T+'/bios.bin','-device','loader,file=%s/pc/vbios.rom,addr=0xC0000,force-raw=on'%BIN]
    if who=='ours': open(T+'/bios.bin','wb').write(open(BIN+'/pc/bios.rom','rb').read())
    q=subprocess.Popen(['qemu-system-i386',*x,'-m','8','-display','none','-no-reboot','-drive',f'file={img},format=raw,if=ide','-debugcon','file:'+T+'/o','-monitor','none','-qmp',f'unix:{T}/m,server,nowait','-serial','none','-parallel','none'],stderr=subprocess.DEVNULL)
    def get(): return open(T+'/o','rb').read().decode('latin1') if os.path.exists(T+'/o') else ''
    while 'f' not in get()[-20:]: time.sleep(.1)
    time.sleep(.3); c=socket.socket(socket.AF_UNIX); c.connect(T+'/m'); f=c.makefile('rw'); f.readline(); pos=len(get())
    def cmd(o): f.write(json.dumps(o)+'\n'); f.flush(); f.readline()
    def ev(k,dn): cmd({'execute':'input-send-event','arguments':{'events':[{'type':'key','data':{'down':dn,'key':{'type':'qcode','data':ALL[k]}}}]}}); time.sleep(.006)
    cmd({'execute':'qmp_capabilities'})
    for t in tests:
        if t[0][0]in'+-' and len(t[0])>1: ev(t[0][1:],t[0][0]=='+')
        else:
            for k in t: ev(k,True)
            for k in t[::-1]: ev(k,False)
        time.sleep(.03); o=get(); res.append(' '.join(o[pos:].split())); pos=len(o)
    q.kill(); q.wait()
open(outf,'w').write(''.join('+'.join(t)+'\t'+r+'\n' for t,r in zip(tests,res)))
import shutil; shutil.rmtree(T)
