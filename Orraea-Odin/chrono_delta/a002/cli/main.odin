package main
import "../cold"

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
main :: proc(){
 track,temp:mem.Tracking_Allocator
 mem.tracking_allocator_init(&track,context.allocator)
 mem.tracking_allocator_init(&temp,context.temp_allocator,context.allocator)
 context.allocator=mem.tracking_allocator(&track)
 context.temp_allocator=mem.tracking_allocator(&temp)
 gates(&track,&temp)
 buf:[65568]u8
 data:=cold.encode(rs[:],buf[:])
 root:=rs[len(rs)-1].origin_root
 mode:=os.args[1] if len(os.args)>1 else ""
 path:="chrono_delta_snapshot.bin"
 if mode=="" {assert(os.write_entire_file(path,data)==nil)}
 saved,err:=os.read_entire_file(path,context.allocator)
 assert(err==nil&&slice.equal(saved,data)&&cold.reload(saved,root))
 code:=0
 switch mode {
 case "":
 case "--timing":timing()
 case "--byte-flip":saved[0]~=1;if !cold.reload(saved,root){code=4}
 case "--tamper-sweep":
  missed:=0
  for i in 0..<len(data){
   copy(saved,data)
   saved[i]~=1
   if cold.reload(saved,root){missed+=1}
   if i<len(data)-32 {cold.seal(saved);if cold.reload(saved,root){missed+=1}}
   if cold.reload(data[:i],root){missed+=1}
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
 if leaks+bad!=0{code=3}
 mem.tracking_allocator_destroy(&temp)
 mem.tracking_allocator_destroy(&track)
 os.exit(code)
}









