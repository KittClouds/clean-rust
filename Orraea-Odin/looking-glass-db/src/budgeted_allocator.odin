package looking_glass_db

import "core:mem"

Budgeted_Tracking_Allocator :: struct {
 backing: mem.Allocator,
 cap_bytes, live_bytes, peak_live_bytes: u64,
 alloc_count, free_count, resize_count, denied_count, bad_free_count: u64,
}

budgeted_tracking_allocator_init :: proc(a:^Budgeted_Tracking_Allocator,cap_bytes:u64,backing:=context.allocator){
 if a==nil do return
 a^=Budgeted_Tracking_Allocator{backing=backing,cap_bytes=cap_bytes}
}
budgeted_tracking_allocator :: proc(a:^Budgeted_Tracking_Allocator)->mem.Allocator{
 return mem.Allocator{procedure=budgeted_tracking_allocator_proc,data=rawptr(a)}
}
@(private)
budgeted_tracking_allocator_proc :: proc(data:rawptr,mode:mem.Allocator_Mode,size,alignment:int,old_memory:rawptr,old_size:int,loc:=#caller_location)->([]byte,mem.Allocator_Error){
 a:=(^Budgeted_Tracking_Allocator)(data)
 if a==nil do return nil,.Invalid_Argument
 switch mode {
 case .Alloc,.Alloc_Non_Zeroed:
  if size<0||a.live_bytes>a.cap_bytes||u64(size)>a.cap_bytes-a.live_bytes {a.denied_count+=1;return nil,.Out_Of_Memory}
  result,err:=a.backing.procedure(a.backing.data,mode,size,alignment,nil,0,loc)
  if err==.None {a.live_bytes+=u64(size);a.peak_live_bytes=max(a.peak_live_bytes,a.live_bytes);a.alloc_count+=1}
  return result,err
 case .Free:
  result,err:=a.backing.procedure(a.backing.data,mode,size,alignment,old_memory,old_size,loc)
  if err==.None {if old_size<0||u64(old_size)>a.live_bytes {a.bad_free_count+=1;a.live_bytes=0}else{a.live_bytes-=u64(old_size)};a.free_count+=1}
  return result,err
 case .Resize,.Resize_Non_Zeroed:
  base:=a.live_bytes-min(a.live_bytes,u64(max(old_size,0)))
  if size<0||old_size<0||base>a.cap_bytes||u64(size)>a.cap_bytes-base {a.denied_count+=1;return nil,.Out_Of_Memory}
  result,err:=a.backing.procedure(a.backing.data,mode,size,alignment,old_memory,old_size,loc)
  if err==.None {a.live_bytes=base+u64(size);a.peak_live_bytes=max(a.peak_live_bytes,a.live_bytes);a.resize_count+=1}
  return result,err
 case .Free_All:
  result,err:=a.backing.procedure(a.backing.data,mode,size,alignment,old_memory,old_size,loc)
  if err==.None {a.live_bytes=0}
  return result,err
 case .Query_Features,.Query_Info:
  return a.backing.procedure(a.backing.data,mode,size,alignment,old_memory,old_size,loc)
 }
 return nil,.Mode_Not_Implemented
}

