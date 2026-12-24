# score.py <folder of json [[word,start,end]..]> : WER and word times
import sys,csv,re,json,glob,os,unicodedata,statistics as st
D=sys.argv[2]+"/jamendolyrics"
def norm(w):
    w=unicodedata.normalize("NFKC",w.lower()).replace("’","'"); return re.sub(r"[^\w']","",w).strip("'")
def align(a,b):
    d=[[0]*(len(b)+1) for _ in range(len(a)+1)]
    for i in range(len(a)+1): d[i][0]=i
    for j in range(len(b)+1): d[0][j]=j
    for i in range(1,len(a)+1):
        for j in range(1,len(b)+1): d[i][j]=min(d[i-1][j]+1,d[i][j-1]+1,d[i-1][j-1]+(a[i-1]!=b[j-1]))
    i,j,p=len(a),len(b),[];ins=dele=0
    while i or j:
        if i and j and d[i][j]==d[i-1][j-1]+(a[i-1]!=b[j-1]):
            i-=1;j-=1
            if a[i]==b[j]: p.append((i,j))
        elif i and d[i][j]==d[i-1][j]+1: i-=1;dele+=1
        else: j-=1;ins+=1
    return d[-1][-1],p[::-1],ins,dele
tot=[0,0];errs=[]
for f in sorted(glob.glob(sys.argv[1]+"/*.json")):
    b=os.path.basename(f)[:-5]; got=json.load(open(f,encoding="utf8"))
    if isinstance(got,dict): got=[[w["text"],w["start"],w["end"]] for l in got["lines"] for w in l]
    got=[(norm(w[0]),w[1]) for w in got]; got=[g for g in got if g[0]]
    ref=[norm(w) for w in open(f"{D}/lyrics/{b}.words.txt",encoding="utf8").read().split()]
    times=[float(x["word_start"]) for x in csv.DictReader(open(f"{D}/annotations/words/{b}.csv"))]
    e,p,ins,dele=align(ref,[g[0] for g in got]); own=[got[j][1]-times[i] for i,j in p] if len(times)==len(ref) else []
    tot[0]+=e;tot[1]+=len(ref);errs+=own
    a=sorted(map(abs,own))
    print(f"{b[:38]:38} WER {e/len(ref):.2f} of {len(ref)} ins {ins} del {dele} within .3s {sum(x<.3 for x in a)/max(1,len(a)):.2f} median {st.median(own) if own else 0:+.2f}")
a=sorted(map(abs,errs)); print("TOTAL WER %.3f, median error %.3f (signed %+.3f), within 0.3 s %.2f, p90 %.2f"%(tot[0]/tot[1],a[len(a)//2],st.median(errs),sum(x<.3 for x in a)/len(a),a[int(len(a)*.9)]))
