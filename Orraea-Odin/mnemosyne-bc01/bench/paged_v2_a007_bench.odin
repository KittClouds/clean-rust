package main

import "core:fmt"
import "core:os"
import "core:time"
import mnem "../src"

main :: proc() {
	fmt.println("payload_cap mode cache_slots generations file_bytes chunks reopen_payload_bytes reopen_payload_sha open_read_bytes logical_bytes aligned_bytes query_sha_checks cache_hits cache_misses max_handles handle_evictions hot_cache_scratch_bytes open_ns query_ns")
	caps:=[2]u32{1024,4096}
	for cap in caps {
		directory:=fmt.tprintf("G:/mnemosyne-bc01-target/a007-bench-input-%d",cap)
		modes:=[2]mnem.A007_IO_Mode{.Buffered_OS_Cached,.Unbuffered_No_Cache}
		for mode in modes {
			slot_values:=[3]u32{0,8,32}
			for slots in slot_values {
				reader:mnem.A007_Paged_Reader
				start_open:=time.tick_now()
				open_status:=mnem.a007_paged_open(&reader,directory,slots,mode)
				open_ns:=time.duration_nanoseconds(time.tick_diff(start_open,time.tick_now()))
				if open_status!=.None {fmt.println("open_failed",cap,mode,slots,open_status);os.exit(2)}
				start_query:=time.tick_now()
				for i in 0..<int(reader.chunk_count) {
					entry:=reader.chunks[i]
					_,status:=mnem.a007_paged_read_chunk(&reader,entry.gen_index,entry.chunk_index)
					if status!=.None {fmt.println("page_failed",cap,mode,slots,i,status);mnem.a007_paged_close(&reader);os.exit(3)}
					_,status=mnem.a007_paged_read_chunk(&reader,entry.gen_index,entry.chunk_index)
					if status!=.None {fmt.println("repeat_failed",cap,mode,slots,i,status);mnem.a007_paged_close(&reader);os.exit(4)}
				}
				query_ns:=time.duration_nanoseconds(time.tick_diff(start_query,time.tick_now()))
				file_bytes:u64=0
				for g in reader.gens do file_bytes+=g.file_bytes
				t:=reader.telemetry
				hot_bytes:=u64(len(reader.cache_storage)+len(reader.scratch))
				mode_name:="buffered"
				if mode==.Unbuffered_No_Cache do mode_name="unbuffered"
				fmt.println(cap,mode_name,slots,reader.gen_count,file_bytes,reader.chunk_count,t.reopen_payload_bytes,t.reopen_payload_sha_checks,t.reopen_read_bytes,t.query_logical_bytes,t.query_aligned_bytes,t.query_sha_checks,t.cache_hits,t.cache_misses,t.max_live_handles,t.handle_evictions,hot_bytes,open_ns,query_ns)
				if t.alignment_errors!=0 {fmt.println("alignment_error",t.alignment_errors);mnem.a007_paged_close(&reader);os.exit(5)}
				mnem.a007_paged_close(&reader)
			}
		}
	}
}
