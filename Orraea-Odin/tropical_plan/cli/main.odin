package main
import "../cold"
import p "../src"
import "core:time"

import "core:os"
import "core:fmt"
import "core:mem"
import "core:slice"

import win "core:sys/windows"
foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention="system")
foreign kernel32 {
 GetSystemTimes :: proc(i,k,u:^win.FILETIME)->win.BOOL ---
}
cpu :: proc()->(u64,u64){
 i,k,u:win.FILETIME
 assert(GetSystemTimes(&i,&k,&u)!=false)
 ticks :: proc(t:win.FILETIME)->u64{return u64(t.dwHighDateTime)<<32|u64(t.dwLowDateTime)}
 return ticks(i),ticks(k)+ticks(u)

}
sink:u64
hot :: proc(k:int){
 r:p.Receipt
 out:M
 switch k {
 case 0:r=p.trop_matpow_max_checked(rows[0][:12],32,&out)
 case 1:r=p.bellman_plan_checked(&trap,0,3,path[:3])
 case 2:r=p.minimax_plan_hardened(&game,0,4)
 case 3:r=p.viterbi_decode_checked(rows[3][:4],emit[:],path[:64])
 case 4:r=p.kleene_star_min_plus_checked(rows[5][:16],&out)
 case 5:r=p.karp_max_cycle_mean_exact(rows[6][:10])
 case 6:r=p.forage_pick_highest_voi_edge(&box,0,3)
 case 7:p.trop_matmul_max(&tables[0],&tables[1],12,&out);sink+=u64(out[0][0]);return
 }
 assert(r.status_u8!=8)
 sink+=r.origin_root
}
timing :: proc(){
 names:=[7]string{"MATPOW_12x12_H32","BELLMAN_6x2_H3","MINIMAX_4x2x2_H4","VITERBI_4x64","APSP_16x16","KARP_EIG_10","VOI_PICK_6x2"}
 idle,total:=cpu()
 time.sleep(time.Second)
 ii,tt:=cpu()
 if tt<=total || (tt-total-(ii-idle))*100>(tt-total)*15 {fmt.println("QUIET_HOST_BLOCKED",ii-idle,tt-total);return}
 samples:[7][101]i64
 for &row,k in samples {
  for &x in row {
   start:=time.tick_now()
   for _ in 0..<16 {hot(k)}
   x=i64(time.tick_since(start))>>4
  }
  slice.sort(row[:])
 }
 end,all:=cpu()
 if all<=tt || (all-tt-(end-ii))*100>(all-tt)*15 {fmt.println("QUIET_HOST_BLOCKED",end-ii,all-tt);return}
 fmt.println("idle,total pre and during",ii-idle,tt-total,end-ii,all-tt)
 for row,k in samples {fmt.println(names[k],row[50],row[95])}
}
main :: proc(){
 track,temp:mem.Tracking_Allocator
 mem.tracking_allocator_init(&track,context.allocator)
 mem.tracking_allocator_init(&temp,context.temp_allocator,context.allocator)
 context.allocator=mem.tracking_allocator(&track)
 context.temp_allocator=mem.tracking_allocator(&temp)
 setup()
 gates()
 for k in 0..<8 {hot(k)}
 before:=track.total_allocation_count+temp.total_allocation_count
 for _ in 0..<10000 {for k in 0..<8 {hot(k)}}
 delta:=track.total_allocation_count+temp.total_allocation_count-before
 assert(delta==0)
 fmt.printf(",\"warm_allocs\":%d,\"sink\":%d,\"records\":%d}",delta,sink,count)
 buf:[8224]byte
 data:=cold.encode(rs[:count],buf[:])
 mode:=os.args[1] if len(os.args)>1 else ""
 file:="tropical_plan.bin"
 if mode=="" {assert(os.write_entire_file(file,data)==nil)}
 saved,err:=os.read_entire_file(file,context.allocator)
 restored:[128]p.Receipt
 root:=prev.origin_root
 assert(err==nil && slice.equal(saved,data) && cold.reload(saved,root,restored[:count]) && rs==restored)
 code:=0
 switch mode {
 case "":
 case "--timing":fmt.println();timing()
 case "--byte-flip":saved[0]~=1;if !cold.reload(saved,root,restored[:count]) {code=4}
 case "--tamper-sweep":
  missed:=0
  for i in 0..<len(data) {
   copy(saved,data)
   saved[i]~=1
   if cold.reload(saved,root,restored[:count]) {missed+=1}
   if i<len(data)-32 {cold.seal(saved);if cold.reload(saved,root,restored[:count]) {missed+=1}}
   if cold.reload(data[:i],root,restored[:count]) {missed+=1}
  }
  fmt.eprintfln("bytes=%d missed=%d",len(data),missed)
  assert(missed==0)
 case:code=2
 }
 delete(saved)
 free_all(context.temp_allocator)
 leaks:=len(track.allocation_map)+len(temp.allocation_map)
 bad:=len(track.bad_free_array)+len(temp.bad_free_array)
 fmt.eprintfln("leaks=%d bad=%d",leaks,bad)
 mem.tracking_allocator_destroy(&temp)
 mem.tracking_allocator_destroy(&track)
 if leaks+bad!=0 {os.exit(3)}
 os.exit(code)
}
