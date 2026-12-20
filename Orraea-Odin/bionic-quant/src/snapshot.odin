package bionic_quant

import "core:sync"

MAX_SNAPSHOT_READERS :: 64

Snapshot_Root :: struct {
	view: Index_View,
}

Reader_Epoch :: struct #align(64) {
	pinned_epoch: u64,
}

Retired_Root :: struct {
	root:         ^Snapshot_Root,
	retire_epoch: u64,
}

Snapshot_Store :: struct {
	write_lock:   sync.Mutex,
	root:         uintptr,
	global_epoch: u64,
	readers:      [MAX_SNAPSHOT_READERS]Reader_Epoch,
	retired:      [dynamic]Retired_Root,
}

Snapshot_Handle :: struct {
	root:        ^Snapshot_Root,
	epoch:       u64,
	reader_slot: int,
}

snapshot_store_init :: proc(initial: Index_View) -> Snapshot_Store {
	store: Snapshot_Store
	root := new(Snapshot_Root)
	root^ = Snapshot_Root{view = initial}
	store.root = uintptr(root)
	store.global_epoch = 1
	store.retired = make([dynamic]Retired_Root)
	return store
}

snapshot_acquire :: proc(store: ^Snapshot_Store, reader_slot: int) -> (Snapshot_Handle, bool) {
	if store == nil || reader_slot < 0 || reader_slot >= MAX_SNAPSHOT_READERS do return {}, false
	for {
		epoch := sync.atomic_load_explicit(&store.global_epoch, .Acquire)
		sync.atomic_store_explicit(&store.readers[reader_slot].pinned_epoch, epoch, .Release)
		sync.atomic_thread_fence(.Seq_Cst)
		root := (^Snapshot_Root)(sync.atomic_load_explicit(&store.root, .Acquire))
		if sync.atomic_load_explicit(&store.global_epoch, .Acquire) == epoch {
			return Snapshot_Handle{root = root, epoch = epoch, reader_slot = reader_slot}, root != nil
		}
		sync.atomic_store_explicit(&store.readers[reader_slot].pinned_epoch, 0, .Release)
	}
}

snapshot_release :: proc(store: ^Snapshot_Store, handle: Snapshot_Handle) {
	if store == nil || handle.reader_slot < 0 || handle.reader_slot >= MAX_SNAPSHOT_READERS do return
	sync.atomic_store_explicit(&store.readers[handle.reader_slot].pinned_epoch, 0, .Release)
}

// The writer prepares the complete immutable view before this O(1) root swap.
// Backing slab/vector arrays remain caller-owned and must outlive every root
// that references them; this store retires only the small root descriptor.
snapshot_publish :: proc(store: ^Snapshot_Store, next_view: Index_View) -> bool {
	if store == nil do return false
	sync.mutex_lock(&store.write_lock)
	defer sync.mutex_unlock(&store.write_lock)
	next_root := new(Snapshot_Root)
	next_root^ = Snapshot_Root{view = next_view}
	old_epoch := sync.atomic_load_explicit(&store.global_epoch, .Relaxed)
	old_root := (^Snapshot_Root)(sync.atomic_load_explicit(&store.root, .Acquire))
	sync.atomic_store_explicit(&store.root, uintptr(next_root), .Release)
	sync.atomic_store_explicit(&store.global_epoch, old_epoch + 1, .Release)
	if old_root != nil {
		append(&store.retired, Retired_Root{root = old_root, retire_epoch = old_epoch})
	}
	_ = snapshot_reclaim_locked(store)
	return true
}

snapshot_try_reclaim :: proc(store: ^Snapshot_Store) -> int {
	if store == nil do return 0
	sync.mutex_lock(&store.write_lock)
	defer sync.mutex_unlock(&store.write_lock)
	return snapshot_reclaim_locked(store)
}

snapshot_min_pinned :: proc(store: ^Snapshot_Store) -> u64 {
	if store == nil do return 0
	minimum_pinned := sync.atomic_load_explicit(&store.global_epoch, .Acquire)
	for i in 0..<MAX_SNAPSHOT_READERS {
		pinned := sync.atomic_load_explicit(&store.readers[i].pinned_epoch, .Acquire)
		if pinned != 0 && pinned < minimum_pinned do minimum_pinned = pinned
	}
	return minimum_pinned
}

snapshot_reclaim_locked :: proc(store: ^Snapshot_Store) -> int {
	minimum_pinned := snapshot_min_pinned(store)
	write := 0
	reclaimed := 0
	for retired in store.retired {
		if retired.retire_epoch < minimum_pinned {
			free(retired.root)
			reclaimed += 1
		} else {
			store.retired[write] = retired
			write += 1
		}
	}
	resize(&store.retired, write)
	return reclaimed
}

snapshot_store_destroy :: proc(store: ^Snapshot_Store) -> bool {
	if store == nil do return false
	sync.mutex_lock(&store.write_lock)
	defer sync.mutex_unlock(&store.write_lock)
	for i in 0..<MAX_SNAPSHOT_READERS {
		if sync.atomic_load_explicit(&store.readers[i].pinned_epoch, .Acquire) != 0 do return false
	}
	root := (^Snapshot_Root)(sync.atomic_load_explicit(&store.root, .Acquire))
	if root != nil do free(root)
	for retired in store.retired { free(retired.root) }
	delete(store.retired)
	store.root = 0
	store.global_epoch = 0
	return true
}
