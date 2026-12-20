package looking_glass_db

import "core:mem"
import "core:fmt"
import "core:sys/windows"
import ph "../../pharos-substrate/src"

LGWL_HEADER_BYTES :: 64
LGWL_FRAME_HEADER_BYTES :: 64
LGWL_MAX_FRAME_BYTES :: 16*1024*1024
LGWL_MAGIC :: [8]u8{'L','G','W','L','0','1',0,0}

LGWL_Error :: enum u8 { Ok, Invalid_Input, Io, Bad_Header, Bad_Frame, Too_Large, Allocation_Failure, Callback_Stopped }
LGWL_Store :: struct { allocator: mem.Allocator, path: string, file: windows.HANDLE, base_sequence, next_sequence, generation: u64, opened: bool }
LGWL_Frame :: struct { sequence: u64, operation: u32, key: []u8, payload: []u8 }
LGWL_Replay_Proc :: #type proc(frame: ^LGWL_Frame, user_data: rawptr) -> bool

@(private)
lgwl_put32 :: #force_inline proc(b: []u8,o:int,x:u32){for i in 0..<4 do b[o+i]=u8(x>>(8*u32(i)))}
@(private)
lgwl_put64 :: #force_inline proc(b: []u8,o:int,x:u64){for i in 0..<8 do b[o+i]=u8(x>>(8*u64(i)))}
@(private)
lgwl_get32 :: #force_inline proc(b: []u8,o:int)->u32{x:u32;for i in 0..<4 do x|=u32(b[o+i])<<(8*u32(i));return x}
@(private)
lgwl_get64 :: #force_inline proc(b: []u8,o:int)->u64{x:u64;for i in 0..<8 do x|=u64(b[o+i])<<(8*u64(i));return x}
@(private)
lgwl_wide :: proc(path:string,wide:[]u16)->cstring16{if len(path)==0||len(wide)<len(path)+1 do return nil;return windows.utf8_to_wstring_buf(wide,path)}
@(private)
lgwl_write_all :: proc(h:windows.HANDLE,b:[]u8)->bool{at:=0;for at<len(b){n:windows.DWORD;if !windows.WriteFile(h,raw_data(b[at:]),windows.DWORD(len(b)-at),&n,nil)||n==0 do return false;at+=int(n)};return true}
@(private)
lgwl_read_all :: proc(h:windows.HANDLE,b:[]u8)->bool{at:=0;for at<len(b){n:windows.DWORD;if !windows.ReadFile(h,raw_data(b[at:]),windows.DWORD(len(b)-at),&n,nil)||n==0 do return false;at+=int(n)};return true}
@(private)
lgwl_seek :: proc(h:windows.HANDLE,offset:u64,method:windows.DWORD)->bool{p:windows.LARGE_INTEGER=cast(windows.LARGE_INTEGER)offset;return bool(windows.SetFilePointerEx(h,p,nil,method))}

@(private)
lgwl_make_file_header :: proc(out:[]u8,base_sequence,generation:u64){for &b in out[:LGWL_HEADER_BYTES] do b=0;magic:=LGWL_MAGIC;copy(out[:8],magic[:]);lgwl_put32(out,8,1);lgwl_put32(out,12,LGWL_HEADER_BYTES);lgwl_put64(out,16,base_sequence);lgwl_put64(out,24,generation);d:=ph.blake3_hash(out[:32]);copy(out[32:64],d[:])}

@(private)
lgwl_header_ok :: proc(b:[]u8)->bool{if len(b)!=LGWL_HEADER_BYTES do return false;magic:=LGWL_MAGIC;for i in 0..<8 do if b[i]!=magic[i] do return false;if lgwl_get32(b,8)!=1||lgwl_get32(b,12)!=LGWL_HEADER_BYTES do return false;d:=ph.blake3_hash(b[:32]);for i in 0..<32 do if b[32+i]!=d[i] do return false;return true}

lgwl_open :: proc(path:string,allocator:=context.allocator)->(store:LGWL_Store,status:LGWL_Error){
 store.allocator,store.path=allocator,path
 wide:[2048]u16;wp:=lgwl_wide(path,wide[:]);if wp==nil do return {},.Invalid_Input
 store.file=windows.CreateFileW(wp,windows.GENERIC_READ|windows.GENERIC_WRITE,windows.FILE_SHARE_READ,nil,windows.OPEN_ALWAYS,windows.FILE_ATTRIBUTE_NORMAL|windows.FILE_FLAG_WRITE_THROUGH,nil)
 if store.file==nil||store.file==windows.INVALID_HANDLE_VALUE do return {},.Io
 size:windows.LARGE_INTEGER
 if !windows.GetFileSizeEx(store.file,&size)||size<0 {lgwl_close(&store);return {},.Io}
 if size==0 {
  header:[LGWL_HEADER_BYTES]u8;lgwl_make_file_header(header[:],0,0)
  if !lgwl_seek(store.file,0,windows.FILE_BEGIN)||!lgwl_write_all(store.file,header[:])||!windows.FlushFileBuffers(store.file){lgwl_close(&store);return {},.Io}
 } else {
  header:[LGWL_HEADER_BYTES]u8
  if !lgwl_seek(store.file,0,windows.FILE_BEGIN)||!lgwl_read_all(store.file,header[:])||!lgwl_header_ok(header[:]){lgwl_close(&store);return {},.Bad_Header}
  store.base_sequence,store.generation=lgwl_get64(header[:],16),lgwl_get64(header[:],24)
  store.next_sequence=store.base_sequence
  _,replay_status:=lgwl_replay(path,proc(frame:^LGWL_Frame,user:rawptr)->bool{seq:=frame.sequence+1;ptr:=(^u64)(user);if seq>ptr^ do ptr^=seq;return true},&store.next_sequence,allocator)
  if replay_status!=.Ok {lgwl_close(&store);return {},replay_status}
 }
 store.opened=true
 return store,.Ok
}

lgwl_append :: proc(store:^LGWL_Store,operation:u32,key,payload:[]u8)->(sequence:u64,status:LGWL_Error){
 if store==nil||!store.opened||len(key)==0||len(key)+len(payload)>LGWL_MAX_FRAME_BYTES do return 0,.Invalid_Input
 body:=make([]u8,len(key)+len(payload),store.allocator);if body==nil do return 0,.Allocation_Failure
 defer delete(body,store.allocator);copy(body[:len(key)],key);copy(body[len(key):],payload)
 seq:=store.next_sequence
 header:[LGWL_FRAME_HEADER_BYTES]u8;for &b in header[:] do b=0
 magic:=LGWL_MAGIC;copy(header[:8],magic[:]);lgwl_put64(header[:],8,seq);lgwl_put32(header[:],16,operation);lgwl_put32(header[:],20,u32(len(key)));lgwl_put64(header[:],24,u64(len(payload)))
 digest:=ph.blake3_hash(body);copy(header[32:64],digest[:])
 if !lgwl_seek(store.file,0,windows.FILE_END)||!lgwl_write_all(store.file,header[:])||!lgwl_write_all(store.file,key)||!lgwl_write_all(store.file,payload){return 0,.Io}
 pad:=int((64-u64(len(body))%64)%64);zeros:[64]u8
 if pad>0&&!lgwl_write_all(store.file,zeros[:pad]) do return 0,.Io
 if !windows.FlushFileBuffers(store.file) do return 0,.Io
 store.next_sequence+=1
 return seq,.Ok
}

lgwl_replay_after :: proc(path:string,callback:LGWL_Replay_Proc,user_data:rawptr,after_sequence:u64=0,allocator:=context.allocator)->(frames:u64,status:LGWL_Error){
 wide:[2048]u16;wp:=lgwl_wide(path,wide[:]);if wp==nil||callback==nil do return 0,.Invalid_Input
 h:=windows.CreateFileW(wp,windows.GENERIC_READ,windows.FILE_SHARE_READ|windows.FILE_SHARE_WRITE,nil,windows.OPEN_EXISTING,windows.FILE_ATTRIBUTE_NORMAL,nil)
 if h==nil||h==windows.INVALID_HANDLE_VALUE do return 0,.Io
 defer windows.CloseHandle(h)
 size:windows.LARGE_INTEGER;if !windows.GetFileSizeEx(h,&size)||size<LGWL_HEADER_BYTES do return 0,.Bad_Header
 header:[LGWL_HEADER_BYTES]u8;if !lgwl_read_all(h,header[:])||!lgwl_header_ok(header[:]) do return 0,.Bad_Header
 pos:=u64(LGWL_HEADER_BYTES);file_size:=u64(size);expected_sequence:=lgwl_get64(header[:],16)
 for pos<file_size {
  if file_size-pos<LGWL_FRAME_HEADER_BYTES do return frames,.Bad_Frame
  fh:[LGWL_FRAME_HEADER_BYTES]u8;if !lgwl_read_all(h,fh[:]) do return frames,.Io
  magic:=LGWL_MAGIC;for i in 0..<8 do if fh[i]!=magic[i] do return frames,.Bad_Frame
  seq:=lgwl_get64(fh[:],8);op:=lgwl_get32(fh[:],16);key_len:=int(lgwl_get32(fh[:],20));payload_len:=lgwl_get64(fh[:],24)
  if seq!=expected_sequence do return frames,.Bad_Frame
  if key_len<=0||payload_len>u64(LGWL_MAX_FRAME_BYTES)||u64(key_len)+payload_len>u64(LGWL_MAX_FRAME_BYTES) do return frames,.Too_Large
  body_len:=key_len+int(payload_len);pad:=(64-body_len%64)%64
  if file_size-pos<u64(LGWL_FRAME_HEADER_BYTES+body_len+pad) do return frames,.Bad_Frame
  body:=make([]u8,body_len,allocator);if body==nil do return frames,.Allocation_Failure
  if !lgwl_read_all(h,body){delete(body,allocator);return frames,.Io}
  digest:=ph.blake3_hash(body);for i in 0..<32 do if digest[i]!=fh[32+i]{delete(body,allocator);return frames,.Bad_Frame}
  if seq>=after_sequence {
   frame:=LGWL_Frame{sequence=seq,operation=op,key=body[:key_len],payload=body[key_len:]}
   keep_going:=callback(&frame,user_data);delete(body,allocator)
   if !keep_going do return frames,.Callback_Stopped
  } else {delete(body,allocator)}
  if pad>0 {padding:[64]u8;if !lgwl_read_all(h,padding[:pad]) do return frames,.Io}
  pos+=u64(LGWL_FRAME_HEADER_BYTES+body_len+pad);frames+=1;expected_sequence+=1
 }
 return frames,.Ok
}

lgwl_replay :: proc(path:string,callback:LGWL_Replay_Proc,user_data:rawptr,allocator:=context.allocator)->(frames:u64,status:LGWL_Error){
	return lgwl_replay_after(path,callback,user_data,0,allocator)
}

@(private)
lgwl_compaction_validate_only :: proc(frame:^LGWL_Frame,user_data:rawptr)->bool{_=frame;_=user_data;return true}

// Compacts an already reconstructed current state into an atomic LGDB01
// snapshot. The reserved section 0 stores the replay watermark. If the process
// stops after snapshot publication but before WAL replacement, callers can
// replay only frames above that watermark. The WAL sequence remains monotonic.
lgwl_compact_snapshot :: proc(path,snapshot_path:string,sections:[]LGDB_Section_Input,allocator:=context.allocator)->(frames:u64,status:LGWL_Error){
	store,open_status:=lgwl_open(path,allocator)
	if open_status!=.Ok do return 0,open_status
	defer lgwl_close(&store)
	next_sequence,generation:=store.next_sequence,store.generation
	replayed_frames,replay_status:=lgwl_replay(path,lgwl_compaction_validate_only,nil,allocator)
	frames=replayed_frames
	if replay_status!=.Ok do return frames,replay_status
	for section in sections do if section.section_id==0 do return frames,.Invalid_Input
	watermark:[8]u8;lgwl_put64(watermark[:],0,next_sequence)
	all_sections:=make([]LGDB_Section_Input,len(sections)+1,allocator)
	if all_sections==nil do return frames,.Allocation_Failure
	defer delete(all_sections,allocator)
	all_sections[0]=LGDB_Section_Input{section_id=0,bytes=watermark[:]};copy(all_sections[1:],sections)
	if lgdb01_write_atomic(snapshot_path,all_sections)!=.Ok do return frames,.Io
	// Release the old WAL handle before replacing the file; Windows sharing
	// semantics otherwise correctly reject the atomic rename.
	lgwl_close(&store)
	temp_path:=fmt.tprintf("%s.compact.tmp",path)
	wide_temp:[2048]u16;wide_path:[2048]u16
	wtemp:=lgwl_wide(temp_path,wide_temp[:]);wpath:=lgwl_wide(path,wide_path[:])
	if wtemp==nil||wpath==nil do return frames,.Invalid_Input
	h:=windows.CreateFileW(wtemp,windows.GENERIC_WRITE,windows.FILE_SHARE_READ,nil,windows.CREATE_ALWAYS,windows.FILE_ATTRIBUTE_NORMAL|windows.FILE_FLAG_WRITE_THROUGH,nil)
	if h==nil||h==windows.INVALID_HANDLE_VALUE do return frames,.Io
	header:[LGWL_HEADER_BYTES]u8;lgwl_make_file_header(header[:],next_sequence,generation+1)
	ok:=lgwl_write_all(h,header[:])&&bool(windows.FlushFileBuffers(h));windows.CloseHandle(h)
	if !ok{_=windows.DeleteFileW(wtemp);return frames,.Io}
	if !windows.MoveFileExW(wtemp,wpath,windows.MOVEFILE_REPLACE_EXISTING|windows.MOVEFILE_WRITE_THROUGH){_=windows.DeleteFileW(wtemp);return frames,.Io}
	return frames,.Ok
}

lgwl_close :: proc(store:^LGWL_Store){if store==nil do return;if store.file!=nil&&store.file!=windows.INVALID_HANDLE_VALUE do windows.CloseHandle(store.file);store^={}}

