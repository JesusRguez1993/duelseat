import os,pickle,sys,collections,json,re,difflib
sys.path.insert(0,'os.path.join(os.path.dirname(__file__), "..", "sun")')
from sunlib import norm
idx=pickle.load(open('sys.argv[1]','rb'))
ALIAS={'alacant':'alicante','valencia':'valencia','san sebastian':'donostia','donostia san sebastian':'donostia','eivissa':'ibiza','sagunt':'sagunto','calp':'calpe','xabia':'javea','elche':'elx','castellon de la plana':'castello','palma de mallorca':'palma','lasarte oria':'lasarte','mao':'mahon','maon':'mahon','vitoria gasteiz':'vitoria'}
GEN=set('restaurante restaurant rest bar jatetxea hotel gastrobar taberna asador meson by de del la el los las les l d o a e i y and the cocina casa sushi grill bistro bistrot gastronomico gastronomic gastronomia jatetxe'.split())
GEN-= {'casa','asador','sushi','taberna'}  # these can be part of real names; keep but low weight
GEN|={'restaurante','restaurant'}
def tkey(t):
    t=norm(t); return ALIAS.get(t,t)
byzone=collections.defaultdict(list)
for e in idx: byzone[norm(e[5] or '')].append(e)
zones=[z for z in byzone if z]
def cands(town):
    t=tkey(town); tw=set(t.split()); out=[]
    for z in zones:
        zk=ALIAS.get(z,z); zw=set(zk.split())
        if t==zk or t in zk or zk in t or (tw and tw<=zw) or (len(tw)>1 and zw<=tw and len(zk)>4):
            out.append(z)
    return out
def core(name,townwords):
    w=[x for x in norm(name).split() if x not in GEN and x not in townwords]
    return w
def teq(a,b): return a==b or (len(a)>=6 and len(b)>=6 and difflib.SequenceMatcher(None,a,b).ratio()>=0.93)
def score(award,cat,townwords):
    a=core(award,townwords); c=core(cat,townwords)
    if not a or not c: return 0
    ja,jc=''.join(a),''.join(c)
    if ja==jc: return 1.0
    if len(ja)>=6 and difflib.SequenceMatcher(None,ja,jc).ratio()>=0.94: return 0.97
    # el catálogo contiene el nombre de la distinción entero
    if all(any(teq(x,y) for y in c) for x in a) and (len(ja)>=5 or len(a)>=2): return 0.95
    # el catálogo es la primera parte del nombre de la distinción ("Kirkilla" de "Kirkilla Enea")
    if teq(a[0],c[0]) and all(any(teq(x,y) for y in a) for x in c) and len(c[0])>=5: return 0.92
    return 0
rows=[]
for f,guide in [('m.txt','m'),('r.txt','r')]:
    for l in open(f):
        lvl,name,town=l.rstrip('\n').split('|'); rows.append((guide,int(lvl),name,town))
zc={}
out=collections.defaultdict(list); miss=[]; matched=[]
for g,lvl,name,town in rows:
    zs=zc.get(town) or zc.setdefault(town,cands(town))
    tw=set(tkey(town).split())|set(norm(town).split())
    best=(0,None)
    for z in zs:
        tw2=tw|set(z.split())
        for e in byzone[z]:
            s=score(name,e[1],tw2)
            if s>best[0]: best=(s,e)
    if best[0]>=0.92:
        if [g,lvl] not in out[best[1][0]]: out[best[1][0]].append([g,lvl])
        matched.append((g,lvl,name,town,best[1][1],best[1][5],best[0]))
    else: miss.append((g,lvl,name,town))
print('total',len(rows),'ok',len(matched),'miss',len(miss))
json.dump(out,open('awards_ids.json','w'))
json.dump({'matched':matched,'miss':miss},open('report2.json','w'),ensure_ascii=False)
