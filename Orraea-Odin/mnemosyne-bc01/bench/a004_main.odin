package main

import "core:fmt"
import "core:os"
import mnemosyne "../src"

BENCH_DIR :: "G:/mnemosyne-bc01-target/a004-bench-run"

main :: proc() {
	if os.exists(BENCH_DIR) && os.remove_all(BENCH_DIR) != nil do os.exit(2)
	if os.make_directory_all(BENCH_DIR) != nil do os.exit(3)
	store: mnemosyne.Multi_Gen_Store
	if mnemosyne.multi_gen_init(&store, BENCH_DIR, 1024, mnemosyne.A004_MAX_CACHE_SLOTS) != .None do os.exit(4)
	defer mnemosyne.multi_gen_destroy(&store)

	for gen in 0..<mnemosyne.A004_MAX_GENERATIONS {
		for local in 0..<mnemosyne.A004_MAX_RECORDS_PER_GEN {
			seq := u64(gen*mnemosyne.A004_MAX_RECORDS_PER_GEN+local)
			record := mnemosyne.Cold_H_Record{
				seq = seq,
				item_id = u32(seq),
				kind = mnemosyne.OBSERVATION_KIND,
				root = u8(seq&1),
				outcome = u16((seq/3)&1),
				tick = seq,
			}
			if mnemosyne.multi_gen_append(&store, record, .Flush_On_Seal) != .None do os.exit(5)
		}
		if mnemosyne.multi_gen_seal(&store) != .None do os.exit(6)
	}
	if mnemosyne.store_full_replay_validate(&store) != .None do os.exit(7)
	queries := 0
	for cursor := u64(0); cursor < store.next_seq; cursor += 131 {
		result := mnemosyne.multi_gen_query(&store, cursor)
		if result.status != .None do os.exit(8)
		queries += 1
	}
	fmt.println("schema=mnemosyne-bc01-a004-functional-v1")
	fmt.println("status=PASS")
	fmt.printf("sealed_generations=%d\n", store.gen_count)
	fmt.printf("records=%d\n", store.next_seq)
	fmt.printf("shared_cache_slots=%d\n", store.cache_slots)
	fmt.printf("full_replay_validation=%v\n", true)
	fmt.printf("cursor_queries=%d\n", queries)
	fmt.printf("hot_cache_and_overlay_bytes=%d\n", len(store.cache_storage)+(len(store.overlay.obs_bits)+len(store.overlay.ret_bits))*size_of(u64))
}
