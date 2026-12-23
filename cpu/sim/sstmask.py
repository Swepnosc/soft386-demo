# writes "<file stem> <flag mask> <flag mask with #DE>" for every test file: sstmask.py <SingleStepTests dir> > masks
# A flag that the manual leaves undefined is not compared, except after DIV and IDIV: there the core follows the 386EX (see divq0 and sdiv in ucode/t386.uasm), so
# all six count.
# Bit 16 says that: the recordings carry a mask of their own with the undefined flags taken out, and sst.cpp leaves it aside then.
# What a 386EX pushes with #DE is not known as a rule and stays out.
import csv,sys,os,re
d=sys.argv[1]; m={}
for r in csv.DictReader(open(d+'/80386.csv')):
    k=r['op'].upper()+('.'+r['ex'] if r['ex'] else ''); m.setdefault(k,int(r['f_umask'],16) if r['f_umask'] else 0xFFFF)
for f in sorted(os.listdir(d+'/v1_ex_real_mode')):
    n=f.split('.MOO')[0]; k=re.sub('^(67)?(66)?','',n) if n not in('66','67') else n
    v=m.get(k,m.get(n,0xFFFF)); print(n,'%04X %04X'%(0x1FFFF if k in('F6.6','F7.6','F6.7','F7.7') else v,v))
