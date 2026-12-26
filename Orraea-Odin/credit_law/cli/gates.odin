package main
import c "../src"
import "core:fmt"
import "core:mem"
import "core:os"

rs:[dynamic;512]c.Receipt
prev:c.Receipt
pts:[128]c.Point
base:=c.Graph{{0,0,0,-9,3,4},{0,0,0,-9,-3,-2},{1,1,1,2},0}
clean:=[6]c.Rev_Stage{{2,5,17,90},{1,3,41,0},{0,163,19,0},{3,73,0,0},{2,3,11,60},{1,5,88,0}}
hybrid:=[5]c.Rev_Stage{{2,5,17,90},{1,3,41,0},{4,100,0,0},{0,51,27,0},{3,55,0,0}}
x,y:[64]int
pred:[4][8]i32
truth:[8]i32
phi:[4]int
shap :: proc()->c.Receipt{
 p:=[4][]i32{pred[0][:],pred[1][:],pred[2][:],pred[3][:]}
 return c.shapley_credit_exact_int(p[:],truth[:],phi[:],prev)
}
record :: proc(r:c.Receipt){
 assert(r.state_epoch==prev.state_epoch+1)
 append(&rs,r)
 prev=r
}
graph_trial :: proc(initial,target:c.Graph,nz:[]u8=nil,compound:bool=false)->int{
 for &p,i in pts {
  p.target=c.eval_graph(target,p)
  if nz!=nil {p.target+=int(i8(nz[i]))}
 }
 q:=initial
 r:c.Receipt
 if compound {r=c.localize_and_repair_graph_compound(&q,pts[:],prev)}
 else {r=c.localize_single_graph_step(&q,pts[:],prev)}
 record(r)
 if r.result_u64&2==0 {assert(q.a==initial.a)}
 if r.result_u64&4==0 {assert(q.b==initial.b)}
 if r.result_u64&8==0 {assert(q.bnd==initial.bnd)}
 if r.result_u64&16==0 {assert(q.mode==initial.mode)}
 if nz==nil&&r.belnap_u8==1 {assert(r.metric_b_i64==0&&q==target)}
 return int(r.fault_code_u8)
}
pipe_trial :: proc(initial,want:[]c.Rev_Stage,idx:int,noise:[]u8=nil,random_targets:bool=false){
 n:=40 if len(initial)==6 else 64
 for i in 0..<n {
  x[i]=(i*19+7)&255 if n==40 else (i*11+3)&255
  y[i]=c.eval_pipeline(want,x[i])
  if random_targets {y[i]=int(noise[i])} else if noise!=nil {y[i]~=int(noise[i])}
 }
 buf:[6]c.Rev_Stage
 copy(buf[:],initial)
 q:=buf[:len(initial)]
 if n==64 {
  strict:=c.strict_reversible_target_prop(q,x[:n],y[:n],prev)
  assert(strict.fault_code_u8==6&&strict.belnap_u8==2)
  record(strict)
 }
 r:=c.selective_target_prop_localize_and_repair(q,x[:n],y[:n],prev)
 record(r)
 if idx==7 {
  assert(r.belnap_u8==0)
  r=c.meet_in_middle_2stage_repair(q,x[:n],y[:n],prev)
  record(r)
  assert(r.result_u64==18)
 }
 if idx<0 {
  assert(r.belnap_u8==0)
  if idx== -2 {assert(r.fault_code_u8==8&&r.aux_u64<8)}
  for s,i in q {assert(s==initial[i])}
  return
 }
 assert(r.belnap_u8==1&&(idx==7||int(r.stage_idx_u8)==idx))
 for s,i in q {if initial[i]==want[i] {assert(s==initial[i])}}
 for b in 0..<256 {assert(c.eval_pipeline(q,b)==c.eval_pipeline(want,b))}
 fmt.printf(",%v",q)
}
gates :: proc(track,temp:^mem.Tracking_Allocator){
 controls()
 data,err:=os.read_entire_file("inputs.bin",context.allocator)
 assert(err==nil&&len(data)==11664)
 defer delete(data)
 for &p,i in pts {p={int(i8(data[i])),int(i8(data[i+128])),int(data[i+256]),0}}
 for &v,i in truth {
  a,b:=i32(i+1),i32(2*i+1)
  pred[0][i],pred[1][i],pred[2][i]=a,b,-a
  v=a+b
 }
 record(shap())
 assert(phi[0]>0&&phi[1]>0&&phi[2]<0&&phi[3]==0)
 fmt.printf("{{\"phi\":%v,",phi)
 ga,gb,gd,gw:=base,base,base,base
 ga.a[4],ga.a[5]=5,-2
 gb.b[4],gb.b[5]=2,5
 gd.bnd[3]=5
 gw.mode=1
 assert(graph_trial(base,ga)==1)
 assert(graph_trial(base,gb)==2)
 assert(graph_trial(base,gd)==3)
 assert(graph_trial(base,gw)==4)
 alias:=gw
 alias.b=alias.a
 shifted:=alias
 shifted.a[5]+=1
 assert(graph_trial(alias,shifted)==5&&prev.aux_u64==6)
 both:=ga
 both.bnd=gd.bnd
 assert(graph_trial(base,both,nil,true)==7&&prev.result_u64==10)
 stats:[8][3]int
 for i in 0..<80 {
  off:=384+i*128
  nz:=data[off:off+128]
  if graph_trial(base,base,nz)!=0 {stats[i/10][0]+=1}
  if graph_trial(base,ga,nz)==1 {stats[i/10][1]+=1}
  if graph_trial(base,gd,nz)==3 {stats[i/10][2]+=1}
 }
 fmt.printf("\"noise\":%v,\"repairs\":[null",stats)
 for s in stats {assert(s[0]==0)}
 assert(stats[0][1]==10&&stats[0][2]==10&&stats[1][1]>=9&&stats[1][2]>=8)
 for m:=1;m<=15;m+=2 {
  for i in 0..<256 {
   s:=c.Rev_Stage{2,m,17,90}
   ok,b:=c.rev_stage_inv(s,c.rev_stage_fwd(s,i))
   assert(ok&&b==i)
  }
 }
 indexes:=[3]int{0,2,4}
 keys:=[3]int{195,111,153}
 for i in 0..<6 {
  p:=clean
  j:=indexes[i%3]
  p[j][2 if j==2 else 3]=keys[i%3]
  off:=10624+i*40
  pipe_trial(clean[:],p[:],j,data[off:off+40])
 }
 dual:=clean
 dual[1][2],dual[4][3]=199,231
 pipe_trial(clean[:],dual[:],7)
 for j in indexes {
  p:=hybrid
  p[j][3 if j==0 else 1]=238 if j==0 else (140 if j==2 else 199)
  pipe_trial(hybrid[:],p[:],j)
 }
 sat:=hybrid
 sat[2][1]=252
 up:=sat
 up[0][3]=238
 pipe_trial(sat[:],up[:],-2)
 pipe_trial(sat[:],sat[:],-2)
 for i in 0..<20 {
  off:=10864+i*40
  pipe_trial(clean[:],clean[:],-1,data[off:off+40],true)
 }
 for &p in pts {p.target=c.eval_graph(ga,p)}
 warm:[16]c.Point
 for &p,i in warm {
  p.x=(i>>1)-4
  p.y= -8
  p.target=c.eval_graph(ga,p)
 }
 for i in 0..<40 {y[i]=c.eval_pipeline(dual[:],x[i])}
 before:=track.total_allocation_count+temp.total_allocation_count
 for _ in 0..<10000 {
  g:=base
  assert(shap().metric_a_i64==prev_sum())
  assert(c.localize_single_graph_step(&g,warm[:]).fault_code_u8==1&&g==ga)
  p:=clean
  assert(c.strict_reversible_target_prop(p[:],x[:40],y[:40]).belnap_u8==0)
 }
 alloc:=track.total_allocation_count+temp.total_allocation_count-before
 assert(alloc==0)
 fmt.print("],\"diagnoses\":[")
 for r,i in rs {
  if i==0||i>=7&&i<247 {continue}
  if i!=1 {fmt.print(",")}
  fmt.printf("[%d,%d,%d,%d,%d,%d,%d,%d]",r.fault_code_u8,r.belnap_u8,r.stage_idx_u8,r.result_u64,r.aux_u64,r.metric_a_i64,r.metric_b_i64,r.status)
 }
 fmt.printf("],\"warm_allocs\":%d,\"root\":%d}",alloc,prev.origin_root)
}
prev_sum :: proc()->i64{return rs[0].metric_a_i64}


