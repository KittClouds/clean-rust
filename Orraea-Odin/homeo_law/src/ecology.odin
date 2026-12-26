package homeo

counts :: proc(b:^Bank)->(int,int){
 a,s:=0,0
 for v in b.slots {
  if v.state==STATE_ACTIVE {a+=1}
  if v.state==STATE_SHELTERED {s+=1}
 }
 return a,s
}
packed :: proc(b:^Bank)->int{
 a,s:=counts(b)
 return a|s<<16
}
prediction :: proc(b:^Bank,p:Sentinel_Probe)->int{
 t:=0
 for s in b.slots {if s.state==STATE_ACTIVE {t+=eval_law(s.law,p)}}
 return t
}
initialize :: proc(b:^Bank,l:^Ledger){
 for i in 0..<l.n {
  l.g[i]=prediction(b,l.points[i])
  l.e[i]=l.y[i]-l.g[i]
 }
}
verify_conservation_watchdog :: proc(b:^Bank,l:^Ledger,prev:Receipt={})->Receipt{
 drift:=0
 for i in 0..<l.n {
  drift=max(drift,abs(l.g[i]-prediction(b,l.points[i])),abs(l.g[i]+l.e[i]-l.y[i]))
 }
 return seal(prev,CONSERVATION_WD,11 if drift>0 else 0,packed(b),0,drift,0,l.n)
}
atomic_state_transition :: proc(b:^Bank,l:^Ledger,i:int,next:Slot,prev:Receipt={})->Receipt{
 old:=b.slots[i]
 if locked(old)&&(next.law!=old.law||next.state!=old.state||next.role!=old.role){
  return seal(prev,SENTINEL_CAP,8,i,0,0,0,0,old.role,old.state)
 }
 for j in 0..<l.n {
  d:=0
  if next.state==1 {d+=eval_law(next.law,l.points[j])}
  if old.state==1 {d-=eval_law(old.law,l.points[j])}
  l.g[j]+=d
  l.e[j]-=d
 }
 b.slots[i]=next
 code:=ST_OK
 if next.state==2 {code=3}
 if next.state==3 {code=5}
 if next.state==1&&old.state==2 {code=4}
 return seal(prev,DUAL_TIER_CAP,code,i,0,old.state,next.state,l.n,next.role,next.state)
}
same_exact_gate :: proc(a,b:Law_Atom)->bool{
 return a[0]==b[0]&&a[1]==b[1]&&a[2]==b[2]&&a[3]==b[3]
}
consolidate_transitive_exact :: proc(b:^Bank,prev:Receipt={})->Receipt{
 merges,zeros:=0,0
 before:=packed(b)
 for &a,i in b.slots {
  if a.state!=1||a.role==ROLE_SENTINEL {continue}
  for j in i+1..<len(b.slots) {
   s:=&b.slots[j]
   if s.state!=1||s.role==ROLE_SENTINEL||!same_exact_gate(a.law,s.law) {continue}
   a.law[4]+=s.law[4]
   if a.law[0]!=1 {a.law[5]+=s.law[5]}
   s.state=STATE_EVICTED
   merges+=1
  }
  if a.law[4]==0&&(a.law[0]==1||a.law[5]==0) {
   a.state=STATE_EVICTED
   zeros+=1
  }
 }
 return seal(prev,CONSOLIDATE,2 if zeros>0 else (1 if merges>0 else 0),packed(b),merges,before,zeros)
}

shapley_credit_active_int :: proc(b:^Bank,l:^Ledger,phi:^[16]int,prev:Receipt={})->Receipt{
 ids:[8]int
 k:=0
 phi^={}
 for s,i in b.slots {if s.state==1 {assert(k<8);ids[k]=i;k+=1}}
 fact:=[9]int{1,1,2,6,24,120,720,5040,40320}
 n:=1<<uint(k)
 value,sums,bit_index:[256]int
 for j in 0..<k {bit_index[1<<uint(j)]=j}
 for i in 0..<l.n {
  pred:[8]int
  for j in 0..<k {pred[j]=eval_law(b.slots[ids[j]].law,l.points[i])}
  for m in 1..<n {
   rest:=m&(m-1)
   sums[m]=sums[rest]+pred[bit_index[m~rest]]
   value[m]+=abs(l.y[i])-abs(l.y[i]-sums[m])
  }
 }
 total,neg:=0,0
 for j in 0..<k {
  bit:=1<<uint(j)
  slot:=ids[j]
  for m in 0..<n {
   if m&bit!=0 {continue}
   size:=pop(m)
   phi[slot]+=fact[size]*fact[k-1-size]*(value[m|bit]-value[m])
  }
  total+=phi[slot]
  if phi[slot]<0&&b.slots[slot].role!=ROLE_SENTINEL {neg|=1<<uint(slot)}
 }
 assert(total==fact[k]*value[n-1])
 return seal(prev,COUPLED_LOOP,0,neg,n,total,value[n-1],l.n*n)
}
verified_holdout_utility_evict :: proc(b:^Bank,l:^Ledger,prev:Receipt={})->Receipt{
 worst,id:=0,-1
 for s,k in b.slots {
  if s.state!=1||s.role==ROLE_SENTINEL {continue}
  util:=0
  for j:=1;j<l.n;j+=2 {
   e:=l.y[j]-l.g[j]
   util+=abs(e+eval_law(s.law,l.points[j]))-abs(e)
  }
  if util<worst {worst=util;id=k}
 }
 if id<0 {return seal(prev,SPOOF_AUDIT,0,65535,0,0,0)}
 s:=b.slots[id]
 s.state=3
 atomic_state_transition(b,l,id,s)
 return seal(prev,SPOOF_AUDIT,7 if s.utility>0 else 5,id,int(s.utility>0),s.utility,worst,l.n>>1,s.role,3)
}

// Cache only a decision that left both tiers and all predictions unchanged.
// Full input equality includes witness expiry, targets, residuals and capacities.
Governance_Cache :: struct {
 ready:bool,
 bank:Bank,
 ledger:Ledger,
 hits,misses:int,
}
govern_cached :: proc(cache:^Governance_Cache,b:^Bank,l:^Ledger,prev:Receipt={})->Receipt{
 if cache.ready&&cache.bank==b^&&cache.ledger==l^ {
  cache.hits+=1
  return seal(prev,COUPLED_LOOP,0,packed(b),0,0,0)
 }
 cache.misses+=1
 cache.ready=false
 cache.bank=b^
 cache.ledger=l^
 r:=consolidate_and_govern_bank(b,l,prev)
 cache.ready=r.status_u8==0&&cache.bank==b^&&cache.ledger==l^
 return r
}
