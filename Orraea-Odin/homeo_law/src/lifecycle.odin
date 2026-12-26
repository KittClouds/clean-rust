package homeo

locked :: proc(s:Slot)->bool{
 return s.role==ROLE_SENTINEL&&s.probe.expected_y!=0&&eval_law(s.law,s.probe)==int(s.probe.expected_y)
}
can_deactivate_sentinel :: proc(s:Slot,prev:Receipt={})->Receipt{
 return seal(prev,SENTINEL_CAP,8 if locked(s) else 0,0,0,0,0,1,s.role,s.state)
}
victim :: proc(b:^Bank,state:int)->int{
 id:=-1
 for s,i in b.slots {
  if s.state!=state||locked(s) {continue}
  if id<0||s.utility<b.slots[id].utility||s.utility==b.slots[id].utility&&s.last<b.slots[id].last {id=i}
 }
 return id
}
free_slot :: proc(b:^Bank)->int{
 for s,i in b.slots {if s.state==0||s.state==3 {return i}}
 return -1
}
admit_with_sentinel_quota :: proc(b:^Bank,l:^Ledger,s:Slot,prev:Receipt={})->Receipt{
 return dual_tier_admit(b,l,s,prev)
}
dual_tier_admit :: proc(b:^Bank,l:^Ledger,s:Slot,prev:Receipt={})->Receipt{
 assert(b.cap_active>0&&b.cap_shelter>=0&&b.cap_active+b.cap_shelter<=16)
 a,h:=counts(b)
 assert(a<=b.cap_active&&h<=b.cap_shelter)
 demote,evict:=-1,-1
 if a==b.cap_active {
  demote=victim(b,1)
  if demote<0 {return seal(prev,DUAL_TIER_CAP,10,packed(b),0,a,h)}
  if h==b.cap_shelter {
   evict=victim(b,2) if h>0 else demote
   if evict<0 {return seal(prev,DUAL_TIER_CAP,10,packed(b),0,a,h)}
  }
 }
 if s.role==ROLE_SENTINEL {
  sent:=0
  for slot in b.slots {if slot.role==ROLE_SENTINEL&&(slot.state==1||slot.state==2){sent+=1}}
  if sent>=b.cap_active>>1 {return seal(prev,SENTINEL_CAP,9,packed(b),sent,a,h,0,2)}
 }
 code:=0
 if evict>=0 {
  q:=b.slots[evict]
  q.state=3
  atomic_state_transition(b,l,evict,q)
  code=6 if h>0 else 5
 }
 if demote>=0&&demote!=evict {
  q:=b.slots[demote]
  q.state=2
  atomic_state_transition(b,l,demote,q)
  if code==0 {code=3}
 }
 id:=free_slot(b)
 assert(id>=0)
 q:=s
 q.state=1
 atomic_state_transition(b,l,id,q)
 return seal(prev,DUAL_TIER_CAP,code,packed(b),evict if evict>=0 else 65535,a,id,1,s.role,1)
}
consolidate_and_govern_bank :: proc(b:^Bank,l:^Ledger,prev:Receipt={})->Receipt{
 pre:=verify_conservation_watchdog(b,l,prev)
 if pre.status_u8!=0 {return pre}
 tmp,work:=b^,l^
 fold:=consolidate_transitive_exact(&tmp)
 phi:[16]int
 credit:=shapley_credit_active_int(&tmp,&work,&phi)
 for &s,i in tmp.slots {
  if s.state!=1||s.role==ROLE_SENTINEL {continue}
  if phi[i]<0||phi[i]==0&&s.utility<=0 {
   q:=s
   q.state=3 if phi[i]<0 else 2
   atomic_state_transition(&tmp,&work,i,q)
  }
 }
 pressure:=false
 for state in 1..=2 {
  for {
   a,h:=counts(&tmp)
   if state==1&&a<=tmp.cap_active||state==2&&h<=tmp.cap_shelter {break}
   id:=victim(&tmp,state)
   if id<0 {return seal(prev,DUAL_TIER_CAP,10,packed(b),0,0,0)}
   q:=tmp.slots[id]
   q.state=state+1
   atomic_state_transition(&tmp,&work,id,q)
   pressure=true
  }
 }
 b^,l^=tmp,work
 return seal(prev,COUPLED_LOOP,12 if pressure else 0,packed(b),int(fold.aux_u64),int(credit.result_u64),int(fold.metric_b_i64))
}

Schmitt :: struct {
 current,prior,pending,streak,hyst,peak,age,calm,flips:int,
}
start :: proc(initial:int)->Schmitt{return {current=initial,prior=initial,pending= -1,hyst=3,peak=3,age=100}}
schmitt_step :: proc(s:^Schmitt,o,relax:int,asymmetric:bool=false)->bool{
 s.age+=1
 if o==s.current {
  s.pending= -1
  s.streak=0
  s.calm+=1
  if relax>0&&s.calm>=relax&&s.hyst>3 {s.hyst-=1;s.calm=0}
  return false
 }
 s.calm=0
 if o!=s.pending {s.pending=o;s.streak=0}
 s.streak+=1
 threshold:=s.hyst+int(asymmetric&&o==0)
 if s.streak<threshold {return false}
 if relax>0&&o==s.prior&&s.age<=6 {s.hyst=min(6,s.hyst+1);s.peak=max(s.peak,s.hyst)}
 s.current,s.prior=o,s.current
 s.pending= -1
 s.streak,s.age=0,0
 s.flips+=1
 return true
}
run_adaptive_schmitt_stream :: proc(obs,truth:[]int,relax:int,prev:Receipt={},asym:bool=false)->Receipt{
 s:=start(obs[0])
 acc,raw:=0,0
 for o,i in obs {
  schmitt_step(&s,o,relax,asym)
  acc+=int(s.current==truth[i])
  raw+=int(o==truth[i])
 }
 return seal(prev,SCHMITT_HYST,0,s.peak,s.flips,raw,acc,len(obs))
}
run_schmitt_hysteresis_stream :: proc(obs,truth:[]int,prev:Receipt={})->Receipt{
 return run_adaptive_schmitt_stream(obs,truth,0,prev,true)
}
wake_gate_certified :: proc(p,e:[]int)->bool{
 n,ds,d1,dmg,mass:=0,0,0,0,0
 for x,i in p {
  if x==0 {continue}
  n+=1
  change:=abs(e[i])-abs(e[i]-x)
  d1+=change
  mass+=abs(x)
  if change>0 {ds+=1} else if change<0 {ds-=1;dmg-=change}
 }
 return n>=8&&ds>0&&ds*ds>=n*16&&d1*4>=mass&&d1>dmg*2
}
run_sentinel_capacity_race :: proc(protect:bool,prev:Receipt={})->Receipt{
 b:=Bank{cap_active=4,cap_shelter=4}
 l:Ledger
 sentinel:=Slot{law={1,0,7,9,40,0},role=2 if protect else 0,probe={7,0,0,40}}
 dual_tier_admit(&b,&l,sentinel)
 hits,peak:=0,0
 next:=50
 for tick in 1..=400 {
  if tick==next {
   next+=50
   hit:=false
   for &s in b.slots {if s.state==1&&s.law==sentinel.law {hits+=1;s.last=tick;hit=true}}
   if !hit {sentinel.last=tick;dual_tier_admit(&b,&l,sentinel)}
  } else {dual_tier_admit(&b,&l,Slot{law={1,0,tick,tick+1,1,0},last=tick})}
  a,_:=counts(&b)
  peak=max(peak,a)
 }
 return seal(prev,SENTINEL_CAP,0,peak,hits,8,hits,400)
}

