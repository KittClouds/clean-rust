package bionic_quant

import "core:mem"
import "core:slice"
import "core:sync"

AUTO_COMPACT_DEAD_PERCENT :: 20

Slot_Id :: distinct u64

slot_id_make :: #force_inline proc "contextless" (slab_idx: u32, lane: int) -> Slot_Id {
	return Slot_Id((u64(slab_idx) << 5) | u64(lane & 31))
}

slot_id_slab :: #force_inline proc "contextless" (id: Slot_Id) -> u32 {
	return u32(u64(id) >> 5)
}

slot_id_lane :: #force_inline proc "contextless" (id: Slot_Id) -> int {
	return int(u64(id) & 31)
}

Directory_Row_Input :: struct {
	symbol_id: u64,
	acl_mask:  u64,
	vector:    []f32,
	locator:   Exact_Locator,
	has_locator: bool,
}

Directory_Prequantized_Row :: struct {
	symbol_id:   u64,
	acl_mask:    u64,
	vector:      []f32,
	codes:       [PACKED_BYTES]u8,
	bq1_bits:    [SIGN_PLANE_BYTES]u8,
	norm:        f32,
	locator:     Exact_Locator,
	has_locator: bool,
}

Directory_Stats :: struct {
	file_count:        int,
	slab_count:        int,
	live_slots:        u64,
	dead_slots:        u64,
	total_slots:       u64,
	compaction_runs:   u64,
	generations_live:  int,
	published_epoch:   u64,
}

Cow_Generation :: struct {
	retire_epoch:   u64,
	slabs:          []Slab_32,
	sign_planes:    []Sign_Plane_32,
	exact_rows:     []f32,
	exact_norms:    []f32,
	symbol_ids:     []u64,
	exact_locators: []Exact_Locator,
	view:           Index_View,
	allocator:      mem.Allocator,
}

// File-scoped Copy-on-Write update directory with 1-bit slab tombstones,
// automatic compaction above 20% dead slots, and O(1) EBR reader acquisition.
Cow_Directory :: struct {
	space_id:          Space_ID,
	plan:              Hadamard_Plan,
	track_sign_planes: bool,
	auto_compact_pct:  int,
	allocator:         mem.Allocator,

	write_lock:        sync.Mutex,
	store:             Snapshot_Store,
	active_gen:        ^Cow_Generation,
	retired_gens:      [dynamic]^Cow_Generation,

	// Writer-owned mutable working state; readers never touch these directly.
	slabs:             [dynamic]Slab_32,
	sign_planes:       [dynamic]Sign_Plane_32,
	exact_rows:        [dynamic]f32,
	exact_norms:       [dynamic]f32,
	symbol_ids:        [dynamic]u64,
	exact_locators:    [dynamic]Exact_Locator,
	file_slots:        map[u32][dynamic]Slot_Id,
	file_tail_slab:    map[u32]u32,

	live_slots:        u64,
	dead_slots:        u64,
	compaction_runs:   u64,
	generation_seq:    u64,
}

cow_directory_init :: proc(
	space_id: Space_ID,
	track_sign_planes := true,
	auto_compact_pct := AUTO_COMPACT_DEAD_PERCENT,
	allocator := context.allocator,
) -> Cow_Directory {
	dir := Cow_Directory{
		space_id          = space_id,
		plan              = hadamard_plan_init(space_id),
		track_sign_planes = track_sign_planes,
		auto_compact_pct  = auto_compact_pct if auto_compact_pct > 0 else AUTO_COMPACT_DEAD_PERCENT,
		allocator         = allocator,
		retired_gens      = make([dynamic]^Cow_Generation, 0, 8, allocator),
		slabs             = make([dynamic]Slab_32, 0, 16, allocator),
		sign_planes       = make([dynamic]Sign_Plane_32, 0, 16, allocator),
		exact_rows        = make([dynamic]f32, 0, 16*DIMENSION, allocator),
		exact_norms       = make([dynamic]f32, 0, 16, allocator),
		symbol_ids        = make([dynamic]u64, 0, 16, allocator),
		exact_locators    = make([dynamic]Exact_Locator, 0, 16, allocator),
		file_slots        = make(map[u32][dynamic]Slot_Id, 32, allocator),
		file_tail_slab    = make(map[u32]u32, 32, allocator),
		generation_seq    = 1,
	}
	empty_gen := cow_build_generation_locked(&dir)
	dir.active_gen = empty_gen
	dir.store = snapshot_store_init(empty_gen.view)
	return dir
}

cow_directory_destroy :: proc(dir: ^Cow_Directory) -> bool {
	if dir == nil do return false
	if !snapshot_store_destroy(&dir.store) do return false

	if dir.active_gen != nil {
		cow_generation_free(dir.active_gen)
		dir.active_gen = nil
	}
	for g in dir.retired_gens {
		cow_generation_free(g)
	}
	delete(dir.retired_gens)
	delete(dir.slabs)
	delete(dir.sign_planes)
	delete(dir.exact_rows)
	delete(dir.exact_norms)
	delete(dir.symbol_ids)
	delete(dir.exact_locators)
	for _, slots in dir.file_slots {
		delete(slots)
	}
	delete(dir.file_slots)
	delete(dir.file_tail_slab)
	dir^ = {}
	return true
}

cow_acquire :: proc(dir: ^Cow_Directory, reader_slot: int) -> (Snapshot_Handle, bool) {
	if dir == nil do return {}, false
	return snapshot_acquire(&dir.store, reader_slot)
}

cow_release :: proc(dir: ^Cow_Directory, handle: Snapshot_Handle) {
	if dir == nil do return
	snapshot_release(&dir.store, handle)
}

cow_try_reclaim :: proc(dir: ^Cow_Directory) -> int {
	if dir == nil do return 0
	sync.mutex_lock(&dir.write_lock)
	defer sync.mutex_unlock(&dir.write_lock)
	return cow_reclaim_locked(dir)
}

cow_upsert_file :: proc(
	dir: ^Cow_Directory,
	file_id: u32,
	rows: []Directory_Row_Input,
	publish := true,
) -> (compacted: bool, ok: bool) {
	if dir == nil do return false, false
	transform_work: [DIMENSION]f32
	quantized: Quantized_Vector

	// Validate & quantize before taking the write lock or mutating directory state.
	prepared := make([]Quantized_Vector, len(rows), context.temp_allocator)
	for row, idx in rows {
		if len(row.vector) != DIMENSION do return false, false
		if !quantize_vector_with_plan(row.vector, dir.plan, &quantized, transform_work[:]) {
			return false, false
		}
		prepared[idx] = quantized
	}

	sync.mutex_lock(&dir.write_lock)
	defer sync.mutex_unlock(&dir.write_lock)

	cow_tombstone_file_locked(dir, file_id)
	dir.generation_seq += 1

	if len(rows) > 0 {
		slots, has_slots := &dir.file_slots[file_id]
		if !has_slots {
			dir.file_slots[file_id] = make([dynamic]Slot_Id, 0, len(rows), dir.allocator)
			slots = &dir.file_slots[file_id]
		}
		for row, idx in rows {
			q := prepared[idx]
			row_id := u32(len(dir.symbol_ids))
			append(&dir.symbol_ids, row.symbol_id)
			append(&dir.exact_norms, q.norm)
			append(&dir.exact_rows, ..row.vector)
			append(&dir.exact_locators, row.locator if row.has_locator else Exact_Locator{})

			slab_idx := cow_ensure_file_slab_locked(dir, file_id)
			lane := int(dir.slabs[slab_idx].header.row_count)
			meta := Row_Metadata{
				symbol_id = row.symbol_id,
				acl_mask  = row.acl_mask,
				row_id    = row_id,
				norm      = q.norm,
			}
			append_ok := slab_append(&dir.slabs[slab_idx], q, meta)
			assert(append_ok)
			if dir.track_sign_planes {
				sign_plane_set_lane(&dir.sign_planes[slab_idx], lane, q)
			}
			append(slots, slot_id_make(slab_idx, lane))
			dir.live_slots += 1
		}
	}

	total_slots := dir.live_slots + dir.dead_slots
	if total_slots > 0 && dir.dead_slots * 100 > total_slots * u64(dir.auto_compact_pct) {
		cow_compact_locked(dir)
		compacted = true
	}
	if publish {
		cow_publish_locked(dir)
	}
	return compacted, true
}

cow_upsert_prequantized_file :: proc(
	dir: ^Cow_Directory,
	file_id: u32,
	rows: []Directory_Prequantized_Row,
	publish := true,
) -> (compacted: bool, ok: bool) {
	if dir == nil do return false, false
	for row in rows {
		if len(row.vector) != DIMENSION do return false, false
	}

	sync.mutex_lock(&dir.write_lock)
	defer sync.mutex_unlock(&dir.write_lock)

	cow_tombstone_file_locked(dir, file_id)
	dir.generation_seq += 1

	if len(rows) > 0 {
		slots, has_slots := &dir.file_slots[file_id]
		if !has_slots {
			dir.file_slots[file_id] = make([dynamic]Slot_Id, 0, len(rows), dir.allocator)
			slots = &dir.file_slots[file_id]
		}
		for row in rows {
			q := Quantized_Vector{codes = row.codes, norm = row.norm}
			row_id := u32(len(dir.symbol_ids))
			append(&dir.symbol_ids, row.symbol_id)
			append(&dir.exact_norms, row.norm)
			append(&dir.exact_rows, ..row.vector)
			append(&dir.exact_locators, row.locator if row.has_locator else Exact_Locator{})

			slab_idx := cow_ensure_file_slab_locked(dir, file_id)
			lane := int(dir.slabs[slab_idx].header.row_count)
			meta := Row_Metadata{
				symbol_id = row.symbol_id,
				acl_mask  = row.acl_mask,
				row_id    = row_id,
				norm      = row.norm,
			}
			append_ok := slab_append(&dir.slabs[slab_idx], q, meta)
			assert(append_ok)
			if dir.track_sign_planes {
				dir.sign_planes[slab_idx].bits[lane] = row.bq1_bits
			}
			append(slots, slot_id_make(slab_idx, lane))
			dir.live_slots += 1
		}
	}

	total_slots := dir.live_slots + dir.dead_slots
	if total_slots > 0 && dir.dead_slots * 100 > total_slots * u64(dir.auto_compact_pct) {
		cow_compact_locked(dir)
		compacted = true
	}
	if publish {
		cow_publish_locked(dir)
	}
	return compacted, true
}

cow_delete_file :: proc(dir: ^Cow_Directory, file_id: u32, publish := true) -> (compacted: bool, ok: bool) {
	if dir == nil do return false, false
	sync.mutex_lock(&dir.write_lock)
	defer sync.mutex_unlock(&dir.write_lock)

	cow_tombstone_file_locked(dir, file_id)
	dir.generation_seq += 1

	total_slots := dir.live_slots + dir.dead_slots
	if total_slots > 0 && dir.dead_slots * 100 > total_slots * u64(dir.auto_compact_pct) {
		cow_compact_locked(dir)
		compacted = true
	}
	if publish {
		cow_publish_locked(dir)
	}
	return compacted, true
}

cow_publish :: proc(dir: ^Cow_Directory) -> bool {
	if dir == nil do return false
	sync.mutex_lock(&dir.write_lock)
	defer sync.mutex_unlock(&dir.write_lock)
	cow_publish_locked(dir)
	return true
}

cow_compact :: proc(dir: ^Cow_Directory, publish := true) -> bool {
	if dir == nil do return false
	sync.mutex_lock(&dir.write_lock)
	defer sync.mutex_unlock(&dir.write_lock)
	cow_compact_locked(dir)
	if publish {
		cow_publish_locked(dir)
	}
	return true
}

cow_file_slots :: proc(dir: ^Cow_Directory, file_id: u32, allocator := context.allocator) -> ([]Slot_Id, bool) {
	if dir == nil do return nil, false
	sync.mutex_lock(&dir.write_lock)
	defer sync.mutex_unlock(&dir.write_lock)
	slots, ok := dir.file_slots[file_id]
	if !ok || len(slots) == 0 do return nil, false
	out := make([]Slot_Id, len(slots), allocator)
	copy(out, slots[:])
	return out, true
}

cow_stats :: proc(dir: ^Cow_Directory) -> Directory_Stats {
	if dir == nil do return {}
	sync.mutex_lock(&dir.write_lock)
	defer sync.mutex_unlock(&dir.write_lock)
	return Directory_Stats{
		file_count       = len(dir.file_slots),
		slab_count       = len(dir.slabs),
		live_slots       = dir.live_slots,
		dead_slots       = dir.dead_slots,
		total_slots      = dir.live_slots + dir.dead_slots,
		compaction_runs  = dir.compaction_runs,
		generations_live = len(dir.retired_gens) + (1 if dir.active_gen != nil else 0),
		published_epoch  = sync.atomic_load_explicit(&dir.store.global_epoch, .Acquire),
	}
}

@(private)
cow_tombstone_file_locked :: proc(dir: ^Cow_Directory, file_id: u32) {
	slots, ok := &dir.file_slots[file_id]
	if !ok do return
	for sid in slots^ {
		s_idx := int(slot_id_slab(sid))
		lane := slot_id_lane(sid)
		if s_idx < len(dir.slabs) {
			if slab_tombstone(&dir.slabs[s_idx], lane) {
				if dir.live_slots > 0 do dir.live_slots -= 1
				dir.dead_slots += 1
			}
		}
	}
	clear(slots)
}

@(private)
cow_ensure_file_slab_locked :: proc(dir: ^Cow_Directory, file_id: u32) -> u32 {
	if tail_idx, ok := dir.file_tail_slab[file_id]; ok {
		if int(tail_idx) < len(dir.slabs) &&
			dir.slabs[tail_idx].header.file_id == file_id &&
			dir.slabs[tail_idx].header.row_count < SLAB_ROWS {
			return tail_idx
		}
	}
	new_idx := u32(len(dir.slabs))
	slab: Slab_32
	slab.header.file_id = file_id
	slab.header.generation = dir.generation_seq
	append(&dir.slabs, slab)
	if dir.track_sign_planes {
		append(&dir.sign_planes, Sign_Plane_32{})
	}
	dir.file_tail_slab[file_id] = new_idx
	return new_idx
}

@(private)
sign_plane_set_lane :: #force_inline proc(plane: ^Sign_Plane_32, lane: int, q: Quantized_Vector) {
	#no_bounds_check for dim in 0..<DIMENSION {
		packed := q.codes[dim >> 1]
		code := packed & 0x0f if (dim & 1) == 0 else packed >> 4
		if code >= 8 {
			plane.bits[lane][dim >> 3] |= u8(1) << u32(dim & 7)
		}
	}
}

@(private)
cow_compact_locked :: proc(dir: ^Cow_Directory) {
	file_ids := make([dynamic]u32, 0, len(dir.file_slots), context.temp_allocator)
	for fid, slots in dir.file_slots {
		if len(slots) > 0 {
			append(&file_ids, fid)
		}
	}
	slice.sort(file_ids[:])

	new_slabs := make([dynamic]Slab_32, 0, int(dir.live_slots/SLAB_ROWS)+len(file_ids), dir.allocator)
	new_planes := make([dynamic]Sign_Plane_32, 0, cap(new_slabs) if dir.track_sign_planes else 0, dir.allocator)
	new_exact := make([dynamic]f32, 0, int(dir.live_slots)*DIMENSION, dir.allocator)
	new_norms := make([dynamic]f32, 0, int(dir.live_slots), dir.allocator)
	new_syms := make([dynamic]u64, 0, int(dir.live_slots), dir.allocator)
	new_locs := make([dynamic]Exact_Locator, 0, int(dir.live_slots), dir.allocator)

	clear(&dir.file_tail_slab)

	// Remove empty file entries from directory map.
	dead_fids := make([dynamic]u32, 0, 8, context.temp_allocator)
	for fid, slots in dir.file_slots {
		if len(slots) == 0 do append(&dead_fids, fid)
	}
	for fid in dead_fids {
		if slots, ok := dir.file_slots[fid]; ok {
			delete(slots)
			delete_key(&dir.file_slots, fid)
		}
	}

	new_live: u64
	for fid in file_ids {
		slots := &dir.file_slots[fid]
		old_count := len(slots^)
		if old_count == 0 do continue

		rebuilt := make([dynamic]Slot_Id, 0, old_count, dir.allocator)
		cur_slab_idx: u32 = max(u32)
		for sid in slots^ {
			s_idx := int(slot_id_slab(sid))
			lane := slot_id_lane(sid)
			if s_idx >= len(dir.slabs) do continue
			old_slab := &dir.slabs[s_idx]
			if lane >= int(old_slab.header.row_count) || (old_slab.header.live_mask & (u32(1) << u32(lane))) == 0 {
				continue
			}
			old_meta := old_slab.metadata[lane]
			old_row := int(old_meta.row_id)
			if old_row >= len(dir.symbol_ids) do continue

			if cur_slab_idx == max(u32) || new_slabs[cur_slab_idx].header.row_count >= SLAB_ROWS {
				cur_slab_idx = u32(len(new_slabs))
				slab: Slab_32
				slab.header.file_id = fid
				slab.header.generation = old_slab.header.generation
				append(&new_slabs, slab)
				if dir.track_sign_planes {
					append(&new_planes, Sign_Plane_32{})
				}
			}

			new_row_id := u32(len(new_syms))
			append(&new_syms, dir.symbol_ids[old_row])
			append(&new_norms, dir.exact_norms[old_row])
			append(&new_exact, ..dir.exact_rows[old_row*DIMENSION : (old_row+1)*DIMENSION])
			append(&new_locs, dir.exact_locators[old_row])

			q: Quantized_Vector
			q.norm = old_meta.norm
			#no_bounds_check for pair in 0..<PACKED_BYTES {
				q.codes[pair] = old_slab.codes[pair*SLAB_ROWS + lane]
			}
			new_lane := int(new_slabs[cur_slab_idx].header.row_count)
			new_meta := old_meta
			new_meta.row_id = new_row_id
			_ = slab_append(&new_slabs[cur_slab_idx], q, new_meta)
			if dir.track_sign_planes {
				sign_plane_set_lane(&new_planes[cur_slab_idx], new_lane, q)
			}
			append(&rebuilt, slot_id_make(cur_slab_idx, new_lane))
			new_live += 1
		}
		delete(slots^)
		dir.file_slots[fid] = rebuilt
		if cur_slab_idx != max(u32) {
			dir.file_tail_slab[fid] = cur_slab_idx
		}
	}

	delete(dir.slabs)
	delete(dir.sign_planes)
	delete(dir.exact_rows)
	delete(dir.exact_norms)
	delete(dir.symbol_ids)
	delete(dir.exact_locators)

	dir.slabs = new_slabs
	dir.sign_planes = new_planes
	dir.exact_rows = new_exact
	dir.exact_norms = new_norms
	dir.symbol_ids = new_syms
	dir.exact_locators = new_locs
	dir.live_slots = new_live
	dir.dead_slots = 0
	dir.compaction_runs += 1
}

@(private)
cow_build_generation_locked :: proc(dir: ^Cow_Directory) -> ^Cow_Generation {
	alloc := dir.allocator
	gen := new(Cow_Generation, alloc)
	gen.allocator = alloc

	if len(dir.slabs) > 0 {
		gen.slabs = make([]Slab_32, len(dir.slabs), alloc)
		copy(gen.slabs, dir.slabs[:])
	}
	if dir.track_sign_planes && len(dir.sign_planes) > 0 {
		gen.sign_planes = make([]Sign_Plane_32, len(dir.sign_planes), alloc)
		copy(gen.sign_planes, dir.sign_planes[:])
	}
	if len(dir.exact_rows) > 0 {
		gen.exact_rows = make([]f32, len(dir.exact_rows), alloc)
		copy(gen.exact_rows, dir.exact_rows[:])
	}
	if len(dir.exact_norms) > 0 {
		gen.exact_norms = make([]f32, len(dir.exact_norms), alloc)
		copy(gen.exact_norms, dir.exact_norms[:])
	}
	if len(dir.symbol_ids) > 0 {
		gen.symbol_ids = make([]u64, len(dir.symbol_ids), alloc)
		copy(gen.symbol_ids, dir.symbol_ids[:])
	}
	if len(dir.exact_locators) > 0 {
		gen.exact_locators = make([]Exact_Locator, len(dir.exact_locators), alloc)
		copy(gen.exact_locators, dir.exact_locators[:])
	}

	gen_bytes: [32]u8
	seq := dir.generation_seq
	for i in 0..<8 {
		gen_bytes[i] = u8(seq >> u32(i*8))
	}
	gen.view = Index_View{
		slabs          = gen.slabs,
		sign_planes    = gen.sign_planes,
		exact_rows     = gen.exact_rows,
		exact_norms    = gen.exact_norms,
		symbol_ids     = gen.symbol_ids,
		exact_locators = gen.exact_locators,
		row_count      = u32(len(gen.symbol_ids)),
		space_id       = dir.space_id,
		generation     = gen_bytes,
	}
	return gen
}

@(private)
cow_generation_free :: proc(gen: ^Cow_Generation) {
	if gen == nil do return
	alloc := gen.allocator
	if gen.slabs != nil do delete(gen.slabs, alloc)
	if gen.sign_planes != nil do delete(gen.sign_planes, alloc)
	if gen.exact_rows != nil do delete(gen.exact_rows, alloc)
	if gen.exact_norms != nil do delete(gen.exact_norms, alloc)
	if gen.symbol_ids != nil do delete(gen.symbol_ids, alloc)
	if gen.exact_locators != nil do delete(gen.exact_locators, alloc)
	free(gen, alloc)
}

@(private)
cow_publish_locked :: proc(dir: ^Cow_Directory) {
	next_gen := cow_build_generation_locked(dir)
	old_epoch := sync.atomic_load_explicit(&dir.store.global_epoch, .Acquire)
	old_gen := dir.active_gen
	dir.active_gen = next_gen
	_ = snapshot_publish(&dir.store, next_gen.view)
	if old_gen != nil {
		old_gen.retire_epoch = old_epoch
		append(&dir.retired_gens, old_gen)
	}
	_ = cow_reclaim_locked(dir)
}

@(private)
cow_reclaim_locked :: proc(dir: ^Cow_Directory) -> int {
	_ = snapshot_try_reclaim(&dir.store)
	minimum_pinned := snapshot_min_pinned(&dir.store)
	write := 0
	reclaimed := 0
	for g in dir.retired_gens {
		if g.retire_epoch < minimum_pinned {
			cow_generation_free(g)
			reclaimed += 1
		} else {
			dir.retired_gens[write] = g
			write += 1
		}
	}
	resize(&dir.retired_gens, write)
	return reclaimed
}
