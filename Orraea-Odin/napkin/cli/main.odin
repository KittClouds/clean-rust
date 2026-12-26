package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:thread"
import "core:time"

import heph "../../hephaestus/src"
import nap "../src"

CELLS :: 820
PER_ROUND :: 16384 // worlds of every cell in one round of the sweep

Row :: struct {
	cell: nap.Cell,
	sum:  [5]u64, // good, covered, uncovered, digest (kept to 32 bits), worlds
}

Forge :: struct {
	ctx:                         ^heph.Heph_Vk_Ctx,
	pipes:                       [nap.Game]heph.Heph_Pipeline,
	wires, unused, tally, stage: heph.Heph_Buffer,
	last:                        [CELLS * 5]u32,
	gpu_ms:                      f64,
}

main :: proc() {
	if len(os.args) != 5 { fmt.eprintln("napkin parity WORLDS SPV_DIR OUT | sweep SECONDS SPV_DIR OUT | replay ROUNDS SPV_DIR OUT"); os.exit(2) }
	amount, ok := strconv.parse_int(os.args[2])
	if !ok || amount <= 0 { fmt.eprintln("bad amount"); os.exit(2) }
	rows := make([]Row, CELLS)
	at := 0
	for g in nap.Game { for i in 0 ..< nap.cells_of(g) { rows[at].cell = nap.cell_at(g, i); at += 1 } }
	assert(at == CELLS)
	f: Forge
	open_forge(&f, os.args[3])
	defer close_forge(&f)

	fine := true
	switch os.args[1] {
	case "parity":
		assert(amount <= 1 << 20)
		round(&f, rows, 0, u32(amount))
		fine = parity(rows, u32(amount))
	case "sweep", "replay":
		t := time.tick_now()
		rounds := 0
		for {
			if os.args[1] == "replay" ? rounds == amount : time.duration_seconds(time.tick_since(t)) >= f64(amount) { break }
			round(&f, rows, u32(rounds) * PER_ROUND, PER_ROUND)
			rounds += 1
		}
		fmt.printfln("ROUNDS %d SECONDS %.1f WORLDS %d GPU_SECONDS %.1f DISPATCHES %d", rounds, time.duration_seconds(time.tick_since(t)), u64(rounds) * PER_ROUND * CELLS, f.gpu_ms / 1000, f.ctx.dispatch_count)
	case:
		fmt.eprintln("unknown mode")
		os.exit(2)
	}
	write_rows(rows, os.args[4])
	n := f.ctx.caps.device_name_len
	fmt.printfln("DEVICE %s SUBGROUP %d VALIDATION %v ERRORS %d WARNINGS %d", string(f.ctx.caps.device_name[:n]), f.ctx.caps.subgroup_size, f.ctx.caps.validation_enabled, heph.heph_val_errors(), heph.heph_val_warnings())
	if heph.heph_val_errors() != 0 { fmt.println("FIRST", heph.heph_val_first_msg()); fine = false }
	if !fine { os.exit(1) }
}

must :: proc(err: heph.Heph_Error, loc := #caller_location) {
	if err != .None { fmt.eprintln("Hephaestus:", err, loc); os.exit(3) }
}

open_forge :: proc(f: ^Forge, dir: string) {
	err: heph.Heph_Error
	f.ctx, err = heph.heph_vk_init(true, 64 << 20)
	must(err)
	names := [nap.Game]string{.WIRING = "wiring", .ECHO = "echo", .HEAL = "heal", .LIAR = "liar"}
	for name, g in names { f.pipes[g], err = heph.heph_pipe_load(f.ctx, fmt.tprintf("%s/%s.spv", dir, name)); must(err) }
	f.wires, err = heph.heph_buf_create(f.ctx, 6 * 14 * 4, false); must(err)
	f.unused, err = heph.heph_buf_create(f.ctx, 16, false); must(err)
	f.tally, err = heph.heph_buf_create(f.ctx, size_of(f.last), true); must(err)
	f.stage, err = heph.heph_buf_create(f.ctx, size_of(f.last), false); must(err)
	w := cast([^]u32)f.wires.mapped
	for size in u32(0) ..< 3 { for wiring in u32(0) ..< 2 { units := nap.wire(size, wiring); for u, i in units { w[int(size * 2 + wiring) * 14 + i] = u } } }
	// The counters only ever grow; every round is the difference to what was there before, so nothing has to be cleared.
	must(heph.heph_copy_buf(f.ctx, &f.tally, &f.stage, size_of(f.last)))
	copy(f.last[:], (cast([^]u32)f.stage.mapped)[:CELLS * 5])
}

close_forge :: proc(f: ^Forge) {
	for &p in f.pipes { heph.heph_pipe_destroy(f.ctx, &p) }
	for b in ([4]^heph.Heph_Buffer{&f.wires, &f.unused, &f.tally, &f.stage}) { heph.heph_buf_destroy(f.ctx, b) }
	heph.heph_vk_destroy(f.ctx)
}

// `n` more worlds of every cell, from world `base` on.
round :: proc(f: ^Forge, rows: []Row, base, n: u32) {
	for &r, i in rows {
		pc := heph.Push_Params{n = n, p0 = u32(i), p1 = nap.pack(r.cell), p2 = base, p3 = u32(i)}
		ms, err := heph.heph_dispatch_timed(f.ctx, &f.pipes[r.cell.game], &f.wires, &f.unused, &f.tally, pc, (n + 63) / 64)
		must(err)
		f.gpu_ms += ms
	}
	must(heph.heph_copy_buf(f.ctx, &f.tally, &f.stage, size_of(f.last)))
	now := (cast([^]u32)f.stage.mapped)[:CELLS * 5]
	for &r, i in rows {
		for &s, j in r.sum { s += u64(now[i * 5 + j] - f.last[i * 5 + j]) }
		r.sum[3] &= 0xFFFFFFFF
		assert(now[i * 5 + 4] - f.last[i * 5 + 4] == n)
	}
	copy(f.last[:], now)
}

Job :: struct {
	rows:         []Row,
	from, worlds: u32,
	bad:          int,
}
HANDS :: 8

// The processor plays the same worlds; all five sums of every cell must agree.
parity :: proc(rows: []Row, worlds: u32) -> bool {
	jobs: [HANDS]Job
	hands: [HANDS]^thread.Thread
	for &j, i in jobs {
		j = {rows, u32(i), worlds, 0}
		hands[i] = thread.create_and_start_with_data(&j, proc(p: rawptr) {
			j := cast(^Job)p
			for i := j.from; i < u32(len(j.rows)); i += HANDS {
				t: nap.Tally
				for w in 0 ..< j.worlds { nap.play(j.rows[i].cell, i, w, &t) }
				want := [5]u64{u64(t.good), u64(t.covered), u64(t.uncovered), u64(t.digest), u64(t.worlds)}
				if want != j.rows[i].sum { j.bad += 1; if j.bad == 1 { fmt.println("DIFFERS", i, j.rows[i].cell, want, j.rows[i].sum) } }
			}
		})
	}
	bad := 0
	for h, i in hands { thread.join(h); thread.destroy(h); bad += jobs[i].bad }
	fmt.printfln("PARITY cells %d worlds %d differing %d", len(rows), u64(worlds) * u64(len(rows)), bad)
	return bad == 0
}

write_rows :: proc(rows: []Row, path: string) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "game\tf0\tf1\tf2\tf3\tf4\tf5\tgood\tcovered\tuncovered\tdigest\tworlds\n")
	for r in rows {
		fmt.sbprintf(&b, "%v", r.cell.game)
		for x in r.cell.f { fmt.sbprintf(&b, "\t%d", x) }
		for x in r.sum { fmt.sbprintf(&b, "\t%d", x) }
		strings.write_string(&b, "\n")
	}
	if os.write_entire_file(path, transmute([]u8)strings.to_string(b)) != nil { fmt.eprintln("cannot write", path); os.exit(3) }
}
