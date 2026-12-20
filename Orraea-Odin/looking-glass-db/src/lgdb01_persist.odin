package looking_glass_db

import "core:fmt"
import "core:sys/windows"
import ph "../../pharos-substrate/src"

LGDB_HEADER_BYTES :: 128
LGDB_SECTION_META_BYTES :: 56
LGDB_ALIGNMENT :: 64
LGDB_MAX_SECTIONS :: 64
LGDB_MAGIC :: [8]u8{'L','G','D','B','0','1',0,0}

LGDB_Section_Input :: struct { section_id: u32, bytes: []u8 }
LGDB_Section_Meta :: struct { section_id: u32, flags: u32, offset: u64, byte_len: u64, digest: [32]u8 }
LGDB_Error :: enum u8 { Ok, Invalid_Input, Io, Bad_Header, Bad_Section_Digest, Output_Too_Small, Allocation_Failure }

@(private)
lgdb_u32_put :: #force_inline proc(b: []u8, o: int, x: u32) { for i in 0..<4 do b[o+i] = u8(x >> (8*u32(i))) }
@(private)
lgdb_u64_put :: #force_inline proc(b: []u8, o: int, x: u64) { for i in 0..<8 do b[o+i] = u8(x >> (8*u64(i))) }
@(private)
lgdb_u32_get :: #force_inline proc(b: []u8, o: int) -> u32 { x:u32; for i in 0..<4 do x |= u32(b[o+i]) << (8*u32(i)); return x }
@(private)
lgdb_u64_get :: #force_inline proc(b: []u8, o: int) -> u64 { x:u64; for i in 0..<8 do x |= u64(b[o+i]) << (8*u64(i)); return x }
@(private)
lgdb_wide :: proc(path: string, wide: []u16) -> cstring16 { if len(path)==0 || len(wide)<len(path)+1 do return nil; return windows.utf8_to_wstring_buf(wide,path) }

@(private)
lgdb_write_all :: proc(h: windows.HANDLE, bytes: []u8) -> bool {
 total:=0
 for total<len(bytes) {
  wrote:windows.DWORD
  if !windows.WriteFile(h,raw_data(bytes[total:]),windows.DWORD(len(bytes)-total),&wrote,nil) || wrote==0 do return false
  total+=int(wrote)
 }
 return true
}
@(private)
lgdb_read_at :: proc(h: windows.HANDLE, offset: u64, out: []u8) -> bool {
 pos: windows.LARGE_INTEGER = cast(windows.LARGE_INTEGER)offset
 if !windows.SetFilePointerEx(h,pos,nil,windows.FILE_BEGIN) do return false
 total:=0
 for total<len(out) {
  got:windows.DWORD
  if !windows.ReadFile(h,raw_data(out[total:]),windows.DWORD(len(out)-total),&got,nil) || got==0 do return false
  total+=int(got)
 }
 return true
}
@(private)
lgdb_align64 :: #force_inline proc(x: u64) -> u64 { return (x+63)&~u64(63) }

lgdb01_write_atomic :: proc(path: string, sections: []LGDB_Section_Input) -> LGDB_Error {
 if len(sections)==0 || len(sections)>LGDB_MAX_SECTIONS do return .Invalid_Input
 meta_bytes:=make([]u8,len(sections)*LGDB_SECTION_META_BYTES,context.temp_allocator)
 if meta_bytes==nil do return .Allocation_Failure
 defer delete(meta_bytes,context.temp_allocator)
 metas:=make([]LGDB_Section_Meta,len(sections),context.temp_allocator)
 if metas==nil do return .Allocation_Failure
 defer delete(metas,context.temp_allocator)
 cursor:=lgdb_align64(u64(LGDB_HEADER_BYTES+len(sections)*LGDB_SECTION_META_BYTES))
 for section,i in sections {
  if len(section.bytes)==0 do return .Invalid_Input
  metas[i]=LGDB_Section_Meta{section_id=section.section_id,offset=cursor,byte_len=u64(len(section.bytes)),digest=ph.blake3_hash(section.bytes)}
  cursor=lgdb_align64(cursor+u64(len(section.bytes)))
 }
 for m,i in metas {
  at:=i*LGDB_SECTION_META_BYTES
  lgdb_u32_put(meta_bytes,at,m.section_id);lgdb_u32_put(meta_bytes,at+4,m.flags)
  lgdb_u64_put(meta_bytes,at+8,m.offset);lgdb_u64_put(meta_bytes,at+16,m.byte_len)
  digest:=m.digest;copy(meta_bytes[at+24:at+56],digest[:])
 }
 header:[LGDB_HEADER_BYTES]u8
 magic:=LGDB_MAGIC;copy(header[:8],magic[:])
 lgdb_u32_put(header[:],8,1);lgdb_u32_put(header[:],12,u32(len(sections)))
	lgdb_u64_put(header[:],16,u64(LGDB_HEADER_BYTES));lgdb_u64_put(header[:],24,cursor)
	header_hash:=ph.blake3_hash(header[:32]);copy(header[32:64],header_hash[:])
	metadata_hash:=ph.blake3_hash(meta_bytes);copy(header[64:96],metadata_hash[:])
 temp_path:=fmt.tprintf("%s.tmp",path)
 wide_temp:[2048]u16
 wtemp:=lgdb_wide(temp_path,wide_temp[:])
 if wtemp==nil do return .Invalid_Input
 h:=windows.CreateFileW(wtemp,windows.GENERIC_WRITE,windows.FILE_SHARE_READ,nil,windows.CREATE_ALWAYS,windows.FILE_ATTRIBUTE_NORMAL|windows.FILE_FLAG_WRITE_THROUGH,nil)
 if h==nil || h==windows.INVALID_HANDLE_VALUE do return .Io
 ok:=lgdb_write_all(h,header[:])&&lgdb_write_all(h,meta_bytes)
 zeroes:[LGDB_ALIGNMENT]u8
 written:=u64(LGDB_HEADER_BYTES+len(meta_bytes))
 pad:=int(lgdb_align64(written)-written)
 if ok && pad>0 do ok=lgdb_write_all(h,zeroes[:pad])
 written+=u64(pad)
 for section,i in sections {
  if !ok do break
  if written!=metas[i].offset {
   pad=int(metas[i].offset-written)
   if pad>0 do ok=lgdb_write_all(h,zeroes[:pad])
   written+=u64(pad)
  }
  if ok { ok=lgdb_write_all(h,section.bytes);written+=u64(len(section.bytes)) }
  aligned:=lgdb_align64(written)
  pad=int(aligned-written)
  if ok && pad>0 { ok=lgdb_write_all(h,zeroes[:pad]);written+=u64(pad) }
 }
 if ok do ok=bool(windows.FlushFileBuffers(h))
 windows.CloseHandle(h)
 if !ok { _=windows.DeleteFileW(wtemp);return .Io }
 wide_path:[2048]u16
 wpath:=lgdb_wide(path,wide_path[:])
 if wpath==nil || !windows.MoveFileExW(wtemp,wpath,windows.MOVEFILE_REPLACE_EXISTING|windows.MOVEFILE_WRITE_THROUGH) { _=windows.DeleteFileW(wtemp);return .Io }
 return .Ok
}

@(private)
lgdb_read_metadata :: proc(h: windows.HANDLE, metas: []LGDB_Section_Meta) -> (total_bytes:u64, status:LGDB_Error) {
 header:[LGDB_HEADER_BYTES]u8
	if !lgdb_read_at(h,0,header[:]) do return 0,.Io
 magic:=LGDB_MAGIC
 for i in 0..<8 do if header[i]!=magic[i] do return 0,.Bad_Header
	if lgdb_u32_get(header[:],8)!=1 || lgdb_u32_get(header[:],12)!=u32(len(metas)) || lgdb_u64_get(header[:],16)!=u64(LGDB_HEADER_BYTES) do return 0,.Bad_Header
 hash:=ph.blake3_hash(header[:32])
 for i in 0..<32 do if hash[i]!=header[32+i] do return 0,.Bad_Header
 raw:=make([]u8,len(metas)*LGDB_SECTION_META_BYTES,context.temp_allocator)
 if raw==nil do return 0,.Allocation_Failure
 defer delete(raw,context.temp_allocator)
 if !lgdb_read_at(h,u64(LGDB_HEADER_BYTES),raw) do return 0,.Io
	metadata_hash:=ph.blake3_hash(raw)
	for i in 0..<32 do if metadata_hash[i]!=header[64+i] do return 0,.Bad_Header
 for i in 0..<len(metas) {
  at:=i*LGDB_SECTION_META_BYTES
  m:=LGDB_Section_Meta{section_id=lgdb_u32_get(raw,at),flags=lgdb_u32_get(raw,at+4),offset=lgdb_u64_get(raw,at+8),byte_len=lgdb_u64_get(raw,at+16)}
  copy(m.digest[:],raw[at+24:at+56])
  minimum_data:=lgdb_align64(u64(LGDB_HEADER_BYTES+len(metas)*LGDB_SECTION_META_BYTES))
  total:=lgdb_u64_get(header[:],24)
  if m.byte_len==0 || m.offset%LGDB_ALIGNMENT!=0 || m.offset<minimum_data || m.offset>total || m.byte_len>total-m.offset do return 0,.Bad_Header
  for prior_index in 0..<i {
   prior:=metas[prior_index]
   if prior.section_id==m.section_id do return 0,.Bad_Header
   if m.offset<prior.offset+prior.byte_len && prior.offset<m.offset+m.byte_len do return 0,.Bad_Header
  }
  metas[i]=m
 }
	total:=lgdb_u64_get(header[:],24)
	file_size:windows.LARGE_INTEGER
	if !windows.GetFileSizeEx(h,&file_size)||file_size<0||u64(file_size)!=total do return 0,.Bad_Header
	return total,.Ok
}

lgdb01_read_verified :: proc(path: string, section_id: u32, out: []u8) -> (n:int,status:LGDB_Error) {
 wide:[2048]u16
 wp:=lgdb_wide(path,wide[:]);if wp==nil do return 0,.Invalid_Input
 h:=windows.CreateFileW(wp,windows.GENERIC_READ,windows.FILE_SHARE_READ,nil,windows.OPEN_EXISTING,windows.FILE_ATTRIBUTE_NORMAL,nil)
 if h==nil || h==windows.INVALID_HANDLE_VALUE do return 0,.Io
 defer windows.CloseHandle(h)
	header:[LGDB_HEADER_BYTES]u8
 if !lgdb_read_at(h,0,header[:]) do return 0,.Io
 count:=int(lgdb_u32_get(header[:],12))
 if count<=0 || count>LGDB_MAX_SECTIONS do return 0,.Bad_Header
 metas:=make([]LGDB_Section_Meta,count,context.temp_allocator)
 if metas==nil do return 0,.Allocation_Failure
 defer delete(metas,context.temp_allocator)
 _,meta_status:=lgdb_read_metadata(h,metas);if meta_status!=.Ok do return 0,meta_status
 selected:=-1
 for m,i in metas do if m.section_id==section_id { selected=i;break }
 if selected<0 do return 0,.Invalid_Input
 m:=metas[selected]
 if u64(len(out))<m.byte_len do return 0,.Output_Too_Small
 if !lgdb_read_at(h,m.offset,out[:int(m.byte_len)]) do return 0,.Io
 if ph.blake3_hash(out[:int(m.byte_len)])!=m.digest do return 0,.Bad_Section_Digest
 return int(m.byte_len),.Ok
}

