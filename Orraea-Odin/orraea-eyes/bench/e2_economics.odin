package main

import "core:fmt"
import "core:os"
import "core:sys/windows"
import pe "../physical_eye"

PAGE_BYTES :: 4_096
PAGE_COUNT :: 4_096
SLAB_BYTES :: PAGE_BYTES*PAGE_COUNT
PAGES_PER_QUERY :: 16
QUERY_COUNT :: 128

Bench_Error :: enum u8 {
	None,
	Bad_Arguments,
	Path_Too_Long,
	Open_Failed,
	Event_Failed,
	Read_Failed,
	Warm_Load_Failed,
	Cold_Page_Read_Failed,
	Stage_Failed,
	Memory_Failed,
	Timer_Failed,
	Kernel_Failed,
}

qpc_now :: proc() -> (i64,bool) {
	value: windows.LARGE_INTEGER
	if !windows.QueryPerformanceCounter(&value) { return 0,false }
	return i64(value),true
}

qpc_frequency :: proc() -> (i64,bool) {
	value: windows.LARGE_INTEGER
	if !windows.QueryPerformanceFrequency(&value) { return 0,false }
	return i64(value),true
}

elapsed_ns :: proc(start,end,frequency: i64) -> u64 {
	if end <= start || frequency <= 0 { return 0 }
	return u64((end-start)*1_000_000_000/frequency)
}

wide_path :: proc(path: string, storage: []u16) -> windows.wstring {
	return windows.utf8_to_wstring_buf(storage,path)
}

stage_slab :: proc(path: string) -> Bench_Error {
	wide: [2_048]u16
	wpath := wide_path(path,wide[:])
	if wpath == nil { return .Path_Too_Long }
	h := windows.CreateFileW(wpath,windows.GENERIC_WRITE,0,nil,windows.CREATE_ALWAYS,windows.FILE_ATTRIBUTE_NORMAL,nil)
	if h == nil || h == windows.INVALID_HANDLE_VALUE { return .Open_Failed }
	defer windows.CloseHandle(h)
	data, alloc_err := make([]u8,SLAB_BYTES)
	if alloc_err != nil { return .Memory_Failed }
	defer delete(data)
	for i in 0 ..< len(data) { data[i] = u8((i*37+11)%256) }
	written: windows.DWORD
	if !windows.WriteFile(h,raw_data(data),windows.DWORD(len(data)),&written,nil) || written != windows.DWORD(len(data)) { return .Stage_Failed }
	if !windows.FlushFileBuffers(h) { return .Stage_Failed }
	return .None
}

read_page_overlapped :: proc(h: windows.HANDLE, event: windows.HANDLE, offset: u64, dst: []u8) -> Bench_Error {
	if len(dst) != PAGE_BYTES || offset%PAGE_BYTES != 0 { return .Read_Failed }
	ov: windows.OVERLAPPED
	ov.OffsetFull = offset
	ov.hEvent = event
	windows.ResetEvent(event)
	read: windows.DWORD
	ok := windows.ReadFile(h,raw_data(dst),windows.DWORD(PAGE_BYTES),&read,&ov)
	if !ok {
		last_error := windows.GetLastError()
		if last_error != windows.ERROR_IO_PENDING { fmt.eprintln("ReadFile error",last_error); return .Read_Failed }
		if !windows.GetOverlappedResult(h,&ov,&read,windows.TRUE) { fmt.eprintln("GetOverlappedResult error",windows.GetLastError()); return .Read_Failed }
	}
	if read != windows.DWORD(PAGE_BYTES) { fmt.eprintln("short direct read",read); return .Read_Failed }
	return .None
}

sort_offsets :: proc(offsets: ^[PAGES_PER_QUERY]u64) {
	for i in 1 ..< PAGES_PER_QUERY {
		value := offsets[i]
		j := i
		for j > 0 && offsets[j-1] > value {
			offsets[j] = offsets[j-1]
			j -= 1
		}
		offsets[j] = value
	}
}

run_benchmark :: proc(mode: string, path: string, output_path: string, trace: bool) -> Bench_Error {
	if mode != "warm" && mode != "cold" { return .Bad_Arguments }
	frequency, timer_ok := qpc_frequency()
	if !timer_ok || frequency <= 0 { return .Timer_Failed }
	wide: [2_048]u16
	wpath := wide_path(path,wide[:])
	if wpath == nil { return .Path_Too_Long }
	flags := windows.DWORD(windows.FILE_FLAG_RANDOM_ACCESS)
	if mode == "cold" { flags |= windows.FILE_FLAG_OVERLAPPED|windows.FILE_FLAG_NO_BUFFERING }
	h := windows.CreateFileW(wpath,windows.GENERIC_READ,windows.FILE_SHARE_READ,nil,windows.OPEN_EXISTING,flags,nil)
	if h == nil || h == windows.INVALID_HANDLE_VALUE { return .Open_Failed }
	defer windows.CloseHandle(h)
	if trace { fmt.eprintln("TRACE opened",mode) }
	resident: []u8
	if mode == "warm" {
		loaded, alloc_err := make([]u8,SLAB_BYTES)
		if alloc_err != nil { return .Memory_Failed }
		resident = loaded
		read: windows.DWORD
		if !windows.ReadFile(h,raw_data(resident),windows.DWORD(SLAB_BYTES),&read,nil) || read != windows.DWORD(SLAB_BYTES) { return .Warm_Load_Failed }
		warm_sum: u64 = 0
		for offset in 0 ..< SLAB_BYTES/PAGE_BYTES { warm_sum += u64(resident[offset*PAGE_BYTES]) }
		_ = warm_sum
		if trace { fmt.eprintln("TRACE warm-loaded",read) }
	}
	defer if len(resident) > 0 { delete(resident) }
	event: windows.HANDLE = nil
	if mode == "cold" {
		event = windows.CreateEventW(nil,windows.TRUE,windows.FALSE,nil)
		if event == nil || event == windows.INVALID_HANDLE_VALUE { return .Event_Failed }
	}
	defer if event != nil && event != windows.INVALID_HANDLE_VALUE { windows.CloseHandle(event) }
	aligned := windows.VirtualAlloc(nil,windows.SIZE_T(PAGES_PER_QUERY*PAGE_BYTES),windows.MEM_RESERVE|windows.MEM_COMMIT,windows.PAGE_READWRITE)
	if aligned == nil { return .Memory_Failed }
	defer windows.VirtualFree(aligned,0,windows.MEM_RELEASE)
	page_storage := ([^]u8)(aligned)[:PAGES_PER_QUERY*PAGE_BYTES]
	if trace { fmt.eprintln("TRACE aligned-buffer-ready") }
	cap := pe.Local_PCA_Cap{valid=true,subspace_radius=0.5,residual_radius=0.125}
	cap.basis[0][0] = 1
	cap.basis[1][1] = 1
	cap.basis[2][2] = 1
	cap.basis[3][3] = 1
	cap_query: [pe.PCA_DIMENSIONS]f64
	for i in 0 ..< pe.PCA_DIMENSIONS { cap_query[i] = f64(i+1)/32 }
	screen_ns: u64
	zone_ns: u64
	cut_ns: u64
	io_ns: u64
	blake3_ns: u64
	total_ns: u64
	digest_accumulator: u64 = 0
	checksum: u64 = 0
	for query_id in 0 ..< QUERY_COUNT {
		offsets: [PAGES_PER_QUERY]u64
		for slot in 0 ..< PAGES_PER_QUERY {
			page_id := (query_id*17+slot*37)%PAGE_COUNT
			offsets[slot] = u64(page_id*PAGE_BYTES)
		}
		sort_offsets(&offsets)
		t0, ok0 := qpc_now(); if !ok0 { return .Timer_Failed }
		for offset in offsets { checksum += (offset/PAGE_BYTES*0x9e3779b9) & 0xffff }
		t1, ok1 := qpc_now(); if !ok1 { return .Timer_Failed }
		screen_ns += elapsed_ns(t0,t1,frequency)
		if trace && query_id == 0 { fmt.eprintln("TRACE screen") }
		for _ in 0 ..< PAGES_PER_QUERY {
			result := pe.rank4_subspace_upper(cap,cap_query,.Cold)
			if !result.enabled { return .Kernel_Failed }
			checksum += u64(abs(result.upper)*1_000_000)
		}
		t2, ok2 := qpc_now(); if !ok2 { return .Timer_Failed }
		zone_ns += elapsed_ns(t1,t2,frequency)
		if trace && query_id == 0 { fmt.eprintln("TRACE cap") }
		ranges: [PAGES_PER_QUERY]pe.Byte_Range
		for offset, i in offsets { ranges[i] = {start=offset,end=offset+PAGE_BYTES} }
		coalesced: [PAGES_PER_QUERY]pe.Byte_Range
		cut := pe.coalesce_ranges(ranges[:],2*PAGE_BYTES,coalesced[:])
		if cut.err != .None { return .Kernel_Failed }
		t3, ok3 := qpc_now(); if !ok3 { return .Timer_Failed }
		cut_ns += elapsed_ns(t2,t3,frequency)
		if trace && query_id == 0 { fmt.eprintln("TRACE coalesce") }
		for offset, i in offsets {
			page := page_storage[i*PAGE_BYTES:(i+1)*PAGE_BYTES]
			if mode == "cold" {
				if read_page_overlapped(h,event,offset,page) != .None { return .Cold_Page_Read_Failed }
			} else {
				copy(page,resident[int(offset):int(offset)+PAGE_BYTES])
			}
		}
		t4, ok4 := qpc_now(); if !ok4 { return .Timer_Failed }
		io_ns += elapsed_ns(t3,t4,frequency)
		if trace && query_id == 0 { fmt.eprintln("TRACE page-io") }
		for slot in 0 ..< PAGES_PER_QUERY {
			page := page_storage[slot*PAGE_BYTES:(slot+1)*PAGE_BYTES]
			digest, err := pe.blake3_hash_32(page)
			if err != .None { return .Kernel_Failed }
			for i in 0 ..< 8 { digest_accumulator = (digest_accumulator*0x100000001b3) ~ u64(digest[i]) }
		}
		t5, ok5 := qpc_now(); if !ok5 { return .Timer_Failed }
		blake3_ns += elapsed_ns(t4,t5,frequency)
		if trace && query_id == 0 { fmt.eprintln("TRACE blake3") }
		total_ns += elapsed_ns(t0,t5,frequency)
	}
	builder: [1_024]u8
	line := fmt.bprintf(builder[:],"E2ECONOMICS\t%s\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\n",
		mode,QUERY_COUNT,screen_ns,zone_ns,cut_ns,io_ns,blake3_ns,total_ns,
		u64(QUERY_COUNT*PAGES_PER_QUERY*PAGE_BYTES),checksum,digest_accumulator)
	if len(line) == 0 { return .Stage_Failed }
	if os.write_entire_file(output_path,line) != nil { return .Stage_Failed }
	return .None
}

main :: proc() {
	if len(os.args) == 3 && os.args[1] == "--stage" {
		err := stage_slab(os.args[2])
		if err != .None { fmt.eprintln("stage failed",err); os.exit(1) }
		fmt.println("staged_bytes",SLAB_BYTES)
		return
	}
	if len(os.args) == 5 && os.args[1] == "--run" {
		err := run_benchmark(os.args[2],os.args[3],os.args[4],false)
		if err != .None { fmt.eprintln("benchmark failed",err); os.exit(1) }
		return
	}
	if len(os.args) == 5 && os.args[1] == "--debug" {
		err := run_benchmark(os.args[2],os.args[3],os.args[4],true)
		if err != .None { fmt.eprintln("benchmark failed",err); os.exit(1) }
		return
	}
	fmt.eprintln("usage: e2-economics --stage <path> | --run warm|cold <path> <output.tsv> | --debug warm|cold <path> <output.tsv>")
	os.exit(2)
}
