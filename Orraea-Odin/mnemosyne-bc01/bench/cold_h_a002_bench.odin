package main

import "core:fmt"
import "core:os"
import "core:time"
import mnemosyne "../src"

@(private)
digest_hex :: proc(digest: [32]u8, out: []u8) -> string {
	hex := "0123456789abcdef"
	if len(out) < 64 do return ""
	for i in 0..<32 {
		out[i*2] = hex[digest[i] >> 4]
		out[i*2+1] = hex[digest[i]&0x0f]
	}
	return string(out[:64])
}

@(private)
fixture_path :: proc(cap: u32) -> string {
	switch cap {
	case 64: return "experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-64B/cold_H.bin"
	case 256: return "experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-256B/cold_H.bin"
	case 1024: return "experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-1024B/cold_H.bin"
	case 4096: return "experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-4096B/cold_H.bin"
	}
	return ""
}

@(private)
emit_run :: proc(cap, cache_slots: u32) -> bool {
	started := time.now()
	result := mnemosyne.run_a009_layout(fixture_path(cap), cache_slots)
	elapsed_ms := time.duration_milliseconds(time.since(started))
	hex: [64]u8
	trace := digest_hex(result.decision_trace_sha256, hex[:])
	fmt.printf(
		"RESULT|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%s|%d|%d|%.6f\n",
		cap,
		cache_slots,
		u8(result.status),
		result.query_count,
		result.append_only_retractions,
		result.router_reconstitutions,
		result.router_fast_safe,
		result.router_fast_unsafe,
		result.router_bytes_initial,
		result.router_bytes_retraction,
		result.router_bytes_reconstitution,
		result.router_bytes_total,
		result.router_sha_checks,
		result.oracle_bytes_initial,
		result.oracle_bytes_replay,
		result.oracle_bytes_total,
		result.oracle_sha_checks,
		result.cache_hits,
		result.cache_misses,
		result.warm_query_allocations,
		trace,
		result.fixture_ingest_bytes,
		result.fixture_ingest_sha_checks,
		elapsed_ms,
	)
	return result.status == .None && result.decision_parity_queries == 1000 && result.warm_query_allocations == 0
}

main :: proc() {
	fmt.println("MNEM-BC01-A002-BENCH-V1")
	all_ok := true
	base_caps := [4]u32{64, 256, 1024, 4096}
	cache_caps := [2]u32{1024, 4096}
	cache_slots := [4]u32{0, 4, 16, 32}
	for cap in base_caps {
		if !emit_run(cap, 0) do all_ok = false
	}
	for cap in cache_caps {
		for slots in cache_slots {
			if !emit_run(cap, slots) do all_ok = false
		}
	}
	if !all_ok do os.exit(1)
}
