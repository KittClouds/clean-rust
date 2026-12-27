package main
import "original"

import "core:os"
import "core:fmt"
import "optimized"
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

import "core:time"

busy :: proc(i,a,j,b:u64)->u64 {
 if b<=a||j<i||j-i>b-a {return 10000}
 return 10000-10000*(j-i)/(b-a)
}
main :: proc(){
 original.prepare()
 optimized.prepare()
 names:=[6]string{"SWIGLU_16x16_BP","MOE_8E_TOP2","FEISTEL_4BLK_FWD_INV","INTERVAL_PROP_3N","LORA_FOLD","PURSUIT_FIT_128"}
 reverse:=len(os.args)>1
 for k in 0..<6 {
  for i in 0..<64 {original.exercise(k,i);optimized.exercise(k,i);assert(original.sink==optimized.sink)}
 }
 i,a:=cpu()
 time.sleep(time.Second)
 j,b:=cpu()
 pre:=busy(i,a,j,b)
 if pre>1500 {fmt.printf("QUIET_HOST_BLOCKED %d\n",pre);return}
 times:[6][2][41]int
 for t in 0..<41 {
  for idx in 0..<6 {
   k:=(idx+t)%6
   for pass in 0..<2 {
    arm:=(t+k+pass+int(reverse))&1
    start:=time.tick_now()
    if arm==0 {for m in 0..<16 {original.exercise(k,t*16+m)}}
    else {for m in 0..<16 {optimized.exercise(k,t*16+m)}}
    times[k][arm][t]=int(time.duration_nanoseconds(time.tick_since(start)))>>4
   }
   assert(original.sink==optimized.sink)
  }
 }
 time.sleep(time.Second)
 l,d:=cpu()
 post:=busy(j,b,l,d)
 if post>1500 {fmt.printf("QUIET_HOST_BLOCKED %d %d\n",pre,post);return}
 fmt.printf("PASS %d %d %d\n",pre,post,original.sink)
 for name,k in names {
  for &samples,arm in times[k] {
   fmt.printf("%s %d %v ",name,arm,samples)
   slice.sort(samples[:])
   fmt.printf("%d %d\n",samples[20],samples[38])
  }
 }
}
