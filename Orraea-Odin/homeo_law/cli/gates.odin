package main
import h "../src"
import "core:fmt"
import "core:mem"
import "core:os"

rs:[dynamic;512]h.Receipt
prev:h.Receipt
base:h.Ledger
burst,truth:[300]int
stress:=h.M3{600,900,0,0,600,900,-900,0,600}
sent:=h.Slot{law={1,0,7,9,40,0},role=2,state=1,probe={7,0,0,40}}
bank12,spoof:h.Bank
spoof_l:h.Ledger

save :: proc(r:h.Receipt){
 assert(r.state_epoch==prev.state_epoch+1&&r.origin_root==h.chain(prev.origin_root,r))
 append(&rs,r)
 prev=r
}
check :: proc(b:^h.Bank,l:^h.Ledger){
 assert(h.verify_conservation_watchdog(b,l).status_u8==0)
}
matrices :: proc(data:[]u8){
 canon:=[3]h.M2{{512,102,102,512},{512,1024,1024,512},{512,1024,-1024,512}}
 for m,i in canon {
  ok,_:=h.schur_stable_2x2_q10(m[0],m[1],m[2],m[3])
  assert(ok==(i==0))
 }
 controls:=[3]h.M3{{512,100,0,0,512,100,100,0,512},stress,{0,1024,0,0,0,1024,1024,0,0}}
 for m,i in controls {ok,_:=h.jury_stable_3x3_q10(m);assert(ok==(i==0))}
 fmt.printf("{{\"matrices\":[")
 off:=0
 for i in 0..<128 {
  d:=4 if i<64 else 9
  m:h.M3
  for j in 0..<d {
   m[j]=int(i16(u16(data[off])|u16(data[off+1])<<8))
   off+=2
  }
  ok:=false
  fin:=0
  if d==4 {
   q:=h.M2{m[0],m[1],m[2],m[3]}
   ok,_=h.schur_stable_2x2_q10(q[0],q[1],q[2],q[3])
   save(h.schur_govern_gains_v2_q10(&q,prev))
   stable,_:=h.schur_stable_2x2_q10(q[0],q[1],q[2],q[3])
   assert(stable)
   fin=h.simulate_2d_q10(q)
   copy(m[:4],q[:])
  } else {
   ok,_=h.jury_stable_3x3_q10(m)
   save(h.jury_govern_3x3_q10(&m,prev))
   stable,_:=h.jury_stable_3x3_q10(m)
   assert(stable)
   fin=h.simulate_3d_q10(m)
  }
  assert(!ok&&fin<=4&&prev.status_u8==13)
  if i!=0 {fmt.print(",")}
  fmt.printf("[%d,%d,%d",int(ok),prev.aux_u64,fin)
  for a in m[:d] {fmt.printf(",%d",a)}
  fmt.print("]")
 }
 fmt.print("],")
}
capacity :: proc(){
 save(h.run_sentinel_capacity_race(false,prev))
 raw:=prev.aux_u64
 save(h.run_sentinel_capacity_race(true,prev))
 assert(raw==0&&prev.aux_u64==8&&prev.result_u64<=4)
 fmt.printf("\"race\":[%d,%d],",raw,prev.aux_u64)
 b:=h.Bank{cap_active=4,cap_shelter=4}
 l:=base
 for i in 0..<3 {
  s:=sent
  s.probe.expected_y+=i32(i)
  s.law[4]+=i
  save(h.admit_with_sentinel_quota(&b,&l,s,prev))
  assert(int(prev.status_u8)==(9 if i==2 else 0))
 }
 save(h.can_deactivate_sentinel(b.slots[0],prev))
 assert(prev.status_u8==8)
 b.slots[0].probe.expected_y=0
 save(h.can_deactivate_sentinel(b.slots[0],prev))
 assert(prev.status_u8==0)
 b.slots[0]=sent
 for i in 0..<7 {
  save(h.dual_tier_admit(&b,&l,h.Slot{law={1,0,i,i+1,1,0},utility=i,last=i},prev))
  check(&b,&l)
 }
 assert(prev.status_u8==6&&prev.aux_u64==2&&h.packed(&b)==4+(4<<16)&&b.slots[0]==sent)
 locked:=h.Bank{cap_active=2,cap_shelter=1}
 locked.slots[0],locked.slots[1]=sent,sent
 original:=locked
 l=base
 h.initialize(&locked,&l)
 save(h.dual_tier_admit(&locked,&l,h.Slot{},prev))
 assert(prev.status_u8==10&&prev.belnap_u8==2&&locked==original)
 check(&locked,&l)
}
streams :: proc(data:[]u8){
 a,o:[240]int
 raw:=0
 for &v,i in a {v=int(i>=80&&i<160);o[i]=v}
 for j in 0..<12 {
  i:=j*20+8
  o[i]=1-a[i]
  if j&1==1 {o[i+1]=o[i]}
 }
 for i in 1..<240 {raw+=int(o[i]!=o[i-1])}
 save(h.run_schmitt_hysteresis_stream(o[:],a[:],prev))
 assert(raw>=20&&prev.aux_u64==2&&prev.metric_b_i64>prev.metric_a_i64)
 fmt.printf("\"asym\":[%d,%d,%d,%d],",raw,prev.aux_u64,prev.metric_a_i64,prev.metric_b_i64)
 for i in 0..<300 {truth[i]=int(i>=150)}
 burst=truth
 starts:=[8]int{20,45,70,95,175,200,225,250}
 for i in starts {for j in i..<i+3 {burst[j]=1-truth[j]}}
 fmt.print("\"adaptive\":[")
 relaxes:=[3]int{0,40,64}
 for relax,i in relaxes {
  save(h.run_adaptive_schmitt_stream(burst[:],truth[:],relax,prev))
  if i>0 {fmt.print(",");assert(prev.result_u64==4)}
  fmt.printf("[%d,%d,%d]",prev.aux_u64,prev.metric_b_i64,prev.result_u64)
 }
 fmt.print("],")
 b:=h.Bank{cap_active=1,cap_shelter=2}
 l:=base
 for i in 0..<3 {b.slots[i]={law={0,0,0,-9,0,10+i},state=1 if i==0 else 2}}
 h.initialize(&b,&l)
 state:=h.start(0)
 wakes:=0
 p,e:[64]int
 for tick in 0..<300 {
  regime:=(tick/60)%3
  obs:=(regime+1)%3 if tick%30==14||tick%30==15 else regime
  for j in 0..<128 {l.y[j]=10+regime;l.e[j]=l.y[j]-l.g[j]}
  if h.schmitt_step(&state,obs,0) {
   assert(regime==obs&&b.slots[obs].state==2)
   old:=b.slots[state.prior]
   old.state=2
   next:=b.slots[obs]
   next.state=1
   for j in 0..<64 {p[j]=h.eval_law(next.law,l.points[2*j+1]);e[j]=l.e[2*j+1]+l.g[2*j+1]}
   assert(h.wake_gate_certified(p[:],e[:]))
   save(h.atomic_state_transition(&b,&l,state.prior,old,prev))
   save(h.atomic_state_transition(&b,&l,obs,next,prev))
   wakes+=1
  }
  check(&b,&l)
 }
 assert(wakes==4)
 false_wakes:=0
 for i in 0..<80 {
  for j in 0..<64 {
   k:=2*j+1
   p[j]=h.eval_law({0,0,0,0,3,2},base.points[k])
   e[j]=int(i8(data[i*128+k]))
  }
  false_wakes+=int(h.wake_gate_certified(p[:],e[:]))
 }
 assert(false_wakes==0)
 fmt.printf("\"return_wakes\":%d,\"false_wakes\":%d,",wakes,false_wakes)
}

gates :: proc(track,temp:^mem.Tracking_Allocator){
 data,err:=os.read_entire_file("inputs.bin",context.allocator)
 assert(err==nil&&len(data)==12288)
 defer delete(data)
 base.n=128
 for &p,i in base.points {p={i32(i8(data[i])),i32(i8(data[128+i])),i32(data[256+i]),0}}
 matrices(data[10624:])
 capacity()
 streams(data[384:10624])
 consolidation()
 audit()
 additional_controls()
 coupled()
 before:=track.total_allocation_count+temp.total_allocation_count
 s:=h.start(0)
 for i in 0..<10000 {
  m:=stress
  q:=h.M2{512,1024,-1024,512}
  b:=bank12
  assert(h.schur_govern_gains_v2_q10(&q).status_u8==13)
  assert(h.jury_govern_3x3_q10(&m).status_u8==13)
  assert(h.consolidate_transitive_exact(&b).result_u64==6)
  check(&spoof,&spoof_l)
  h.schmitt_step(&s,burst[i%300],64)
 }
 alloc:=track.total_allocation_count+temp.total_allocation_count-before
 assert(alloc==0&&s.flips>0)
 fmt.printf("\"warm_allocs\":%d,\"root\":%d}",alloc,prev.origin_root)
}


