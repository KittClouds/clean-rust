package law
Visit :: struct {t,parent,g,f:int,s:Step}
visits:[65536]Visit
heap:[65536]int
seen:[262144]u64
generation:u64
less :: proc(i,j:int)->bool{
 a,b:=visits[i],visits[j]
 if a.f!=b.f{return a.f<b.f}
 if a.g!=b.g{return a.g<b.g}
 return i<j
}
prove_best_first :: proc(t,r,m:int,w:[]Word,guided:bool,limit:int=1500,sz:int=36)->(bool,Trace,int){
 if t==r{return true,{},0}
 generation+=1
 seen[t]=generation
 visits[1]={t=t}
 heap[1]=1
 n,last,ex:=1,1,0
 for n>0&&ex<limit{
  id:=heap[1]
  a:=visits[id]
  ex+=1
  heap[1]=heap[n]
  n-=1
  for i:=1;i*2<=n;{
   j:=i*2
   if j<n&&less(heap[j+1],heap[j]){j+=1}
   if !less(heap[j],heap[i]){break}
   heap[i],heap[j]=heap[j],heap[i]
   i=j
  }
  if a.g==128{continue}
  ps:Paths
  all_paths(a.t,&ps)
  for k:=-len(w);k<len(ps);k+=1{
   for j in 0..<(len(ps) if k<0 else 11) {
    s:Step
    if k<0{s={u16(99-k),ps[j]}}else{s={u16(j+1),ps[k]}}
    z:=apply_action(a.t,s,w,m)
    if z==0||seen[z]==generation||term_size(z)>sz{continue}
    if z==r{
     tr:Trace
     append(&tr,s)
     for i:=id;i!=1;i=visits[i].parent {append(&tr,visits[i].s)}
     for i in 0..<(len(tr)>>1){b:=len(tr)-1-i;tr[i],tr[b]=tr[b],tr[i]}
     return true,tr,ex
    }
    if last==len(visits)-1{return false,{},ex}
    seen[z]=generation
    last+=1
    g:=a.g+1
    visits[last]={z,id,g,g*4+heuristic_dist(z,r) if guided else g,s}
    n+=1
    i:=n
    for i>1&&less(last,heap[i>>1]){heap[i]=heap[i>>1];i>>=1}
    heap[i]=last
   }
  }
 }
 return false,{},ex
}
same :: proc(a,b:[]Step)->bool{
 if len(a)!=len(b){return false}
 for s,i in a {if s!=b[i]{return false}}
 return true
}
Candidate :: struct {word:Word,freq,saving:int}
Pool :: [dynamic;512]Candidate
mine :: proc(traces:[]Trace,wt:[]int,w:[]Word,m:int,hard,canon:bool)->Pool{
 pool,out:Pool
 for raw in traces{
  tr:=raw
  if canon {canonicalize_trace(tr[:])}
  for i in 0..<len(tr){for j in i+2..=min(len(tr),i+8){
   q:=rebase_window(tr[i:j])
   if len(q)==0{continue}
   hit:=false
   for &c in pool {if same(q[:],c.word[:]){c.freq+=1;hit=true;break}}
   if !hit {assert(len(pool)<512);append(&pool,Candidate{q,1,0})}
  }}
 }
 for &c in pool {c.saving=(c.freq-1)*(len(c.word)-1)-1}
 for {
  best:=-1
  for c,i in pool {if c.freq>=3&&c.saving>0&&(best<0||c.saving>pool[best].saving){best=i}}
  if best<0{break}
  c:=pool[best]
  pool[best].saving=0
  if hard {
   redundant:=false
   for &chosen in out {
    for j in 0..<(len(chosen.word)-len(c.word)+1){
     sub:=rebase_window(chosen.word[j:j+len(c.word)])
     if same(sub[:],c.word[:]){redundant=true}
    }
   }
   if redundant{continue}
   productive:=false
   for t in wt {
    ps:Paths
    all_paths(t,&ps)
    for p in ps {
     z:=t
     for a in c.word {z=apply_action(z,{a.act_id,compose_path(p,a.path)},w,m);if z==0{break}}
     if z!=0&&z!=t&&term_size(z)<term_size(t){productive=true;break}
    }
    if productive{break}
   }
   if !productive{continue}
  }
  append(&out,c)
 }
 return out
}
mine_words_naive :: proc(ts:[]Trace)->Pool{return mine(ts,nil,nil,0,false,false)}
mine_words_canonical_hardened :: proc(ts:[]Trace,wt:[]int,w:[]Word,m:int)->Pool{return mine(ts,wt,w,m,true,true)}
utility :: proc(w:[]Word,eqs:[][2]int,m:int)->(int,int){
 n,b:=0,0
 for q in eqs {ok,tr,e:=prove_best_first(q[0],q[1],m,w,true);if !ok{return 1000000,1000000};n+=len(tr);b+=e}
 return n,b
}
prune_vocab_by_holdout_utility :: proc(words:[]Word,eqs:[][2]int,m:int)->Vocab{
 kept:Vocab
 n,b:=utility(nil,eqs,m)
 for word in words {
  trial:=kept
  append(&trial,word)
  x,y:=utility(trial[:],eqs,m)
  if x<n||x==n&&y<b {kept=trial;n,b=x,y}
 }
 return kept
}

