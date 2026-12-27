package main
import f "../src"
import "core:mem"
import "core:fmt"
import "core:os"
import "core:time"
import "core:slice"
rs:[dynamic;1024]f.Receipt
Case :: struct {
 h:[64]f.Law_Hyp,
 p:[128]f.Probe_Coord,
 q:[128]bool,
 n,m,z,source:int,
 o:f.Options,
 ys:[]i32,
}
samples:[]i32
stride:int
sensor :: proc(i,s:int,_:f.Probe_Coord)->i32{return samples[i*stride+s]}
frame:f.Frame
bench:[6]Case
calm:[200]int
run :: proc(c:^Case,prev:=f.Receipt{})->f.Receipt{
 samples,stride=c.ys,c.o.budget
 return f.run_forage_session_v3(&frame,c.h[:c.n],c.p[:c.m],c.q[:c.z],c.o,sensor,prev,{c.source,3})
}
sink:u64
exercise :: proc(k:int){
 c:=&bench[k]
 switch k {
 case 0:
  i,v:=f.pick_probe_v3(&frame,c.p[:c.m],c.n,c.o,false)
  sink+=u64(i+v)
 case 5:sink+=f.cusum_monitor_hardened(calm[:]).origin_root
 case:sink+=run(c).origin_root
 }
}
timing :: proc(){
 i,a:=cpu()
 time.sleep(time.Second)
 j,b:=cpu()
 if b<=a||(j-i)*100<(b-a)*85 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
 names:=[6]string{"PICK_16x60","HALVE_33TH","NOISY_MED3_16","SPOOF_JAM_DEF","STRANGER_REFUTE","CUSUM_200"}
 results:[6][41]int
 _=run(&bench[0])
 frame.visits={};f.refresh(&frame,bench[0].p[:60],16,bench[0].o)
 for &times,k in results {
  for &ns in times {
   start:=time.tick_now()
   for _ in 0..<16 {exercise(k)}
   ns=int(time.duration_nanoseconds(time.tick_since(start)))>>4
  }
  slice.sort(times[:])
 }
 time.sleep(time.Second)
 l,d:=cpu()
 if d<=b||(l-j)*100<(d-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
 fmt.eprintfln("busy_bp=%d,%d",10000-10000*(j-i)/(b-a),10000-10000*(l-j)/(d-b))
 for t,k in results {fmt.eprintfln("%s p50_ns=%d p95_ns=%d",names[k],t[20],t[38])}
}
gates :: proc(track,temp:^mem.Tracking_Allocator){
 raw,err:=os.read_entire_file("inputs.bin",context.allocator)
 assert(err==nil)
 defer delete(raw)
 x:=(cast([^]i32)raw_data(raw))[:len(raw)>>2]
 pos:=0
 take :: proc(a:[]i32,k:^int)->int{v:=a[k^];k^+=1;return int(v)}
 prev:f.Receipt
 fmt.print("[")
 for test in 0..<5 {
  drift:[200]int
  n:=200
  if test==0 {for i in 0..<15 {calm[10+i*12]=50 if i&1==0 else -50};drift=calm}
  else if test==1 {n=160;for i:=10;i<n;i+=14 {drift[i]=-50 if i&2==0 else 1000000000}}
  else {n=120;for i in 60..<120 {drift[i]=4 if test==2 else -4 if test==3 else 1000000000}}
  prev=f.cusum_monitor_hardened(drift[:n],prev)
  append(&rs,prev)
  if test>0 {fmt.print(",")}
  fmt.printf("[%d,%d,%d]",prev.result_u64,i64(prev.aux_u64),prev.status_u8)
 }
 lut:u64
 for i in 0..<69633 {lut=f.mix(lut,u64(f.pow2_neg_q16(i64(i))))}
 fmt.printf(",[%d]",lut)
 for pos<len(x){
  c:Case
  c.n=take(x,&pos);c.m=take(x,&pos);c.z=take(x,&pos)
  c.o.budget=take(x,&pos);c.o.min_clean_coords=take(x,&pos)
  c.o.use_costs=take(x,&pos)!=0;c.o.noisy=take(x,&pos)!=0;c.o.allow_quarantine=take(x,&pos)!=0
  c.o.pen_q12=3072;c.o.quar_thresh=2
  c.source=take(x,&pos)
  id:=take(x,&pos)
  for &h in c.h[:c.n] {
   for &a in h.a {a=take(x,&pos)}
   for &a in h.b {a=take(x,&pos)}
   h.pair=take(x,&pos)!=0
  }
  for &p in c.p[:c.m] {p={x[pos],x[pos+1],x[pos+2],x[pos+3]};pos+=4}
  for &q in c.q[:c.z] {q=take(x,&pos)!=0}
  c.ys=x[pos:][:c.m*c.o.budget];pos+=len(c.ys)
  if id>=0&&id<6 {bench[id]=c}
  if id==6 {assert(rs[2].status_u8==8&&rs[2].aux_u64<75)}
  prev=run(&c,prev)
  append(&rs,prev)
  fmt.printf(",[%d,%d,%d,%d,%d,%d,%d,%v]",prev.status_u8,prev.belnap_u8,i64(prev.result_u64),prev.metric_a_i64,prev.metric_b_i64,prev.pins_quar_u8,prev.aux_u64,frame.trace[:frame.spent])
 }
 fmt.println("]")
 start:=track.total_allocation_count+temp.total_allocation_count
 for _ in 0..<10000 {
  exercise(3)
  sink+=u64(frame.best)
  exercise(5)
 }
 _=run(&bench[0]);frame.visits={};f.refresh(&frame,bench[0].p[:60],16,bench[0].o)
 for _ in 0..<10000 {exercise(0)}
 assert(start==track.total_allocation_count+temp.total_allocation_count)
 fmt.eprintfln("warm_calls=10000 allocations=0 sink=%d",sink)
 if len(os.args)>1&&os.args[1]=="--timing" {timing()}
}


