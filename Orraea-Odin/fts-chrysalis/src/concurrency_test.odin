package chrysalis

import "core:testing"
import "core:thread"
import "core:sync"

Concurrent_Reader_Context :: struct {
	set:    ^FST_Set,
	barrier: ^sync.Barrier,
	failed: bool,
}

Concurrent_Key :: proc(id: u64) -> [8]u8 {
	key: [8]u8
	for i in 0..<8 {
		key[i] = u8(id >> u64(i*8))
	}
	return key
}

Concurrent_Reader_Run :: proc(worker: ^thread.Thread) {
	ctx := cast(^Concurrent_Reader_Context)worker.data
	sync.barrier_wait(ctx.barrier)
	for _ in 0..<4_096 {
		for id in 0..<64 {
			key := Concurrent_Key(u64(id))
			if !FST_Set_Contains(ctx.set, key[:]) {
				ctx.failed = true
				return
			}
		}
	}
}

@(test)
test_four_readers_during_repeated_publication :: proc(t: ^testing.T) {
	config := Default_Config()
	config.rebuild_adds = 32
	set, err := FST_Set_New(config)
	testing.expect(t, err == .None)
	defer FST_Set_Destroy(&set)
	for id in 0..<64 {
		key := Concurrent_Key(u64(id))
		result := FST_Set_Insert(&set, key[:])
		testing.expect(t, result.error == .None)
	}
	_ = FST_Set_Force_Rebuild(&set)

	contexts: [4]Concurrent_Reader_Context
	workers: [4]^thread.Thread
	barrier: sync.Barrier
	sync.barrier_init(&barrier, 5)
	for i in 0..<len(workers) {
		contexts[i].set = &set
		contexts[i].barrier = &barrier
		workers[i] = thread.create(Concurrent_Reader_Run)
		workers[i].data = rawptr(&contexts[i])
		thread.start(workers[i])
	}
	sync.barrier_wait(&barrier)
	for id in 64..<1_088 {
		key := Concurrent_Key(u64(id))
		result := FST_Set_Insert(&set, key[:])
		testing.expect(t, result.error == .None)
	}
	for i in 0..<len(workers) {
		thread.join(workers[i])
		thread.destroy(workers[i])
		testing.expectf(t, !contexts[i].failed, "reader %d observed an inconsistent committed key", i)
	}
	testing.expect(t, FST_Set_Len(&set) == 1_088)
}
