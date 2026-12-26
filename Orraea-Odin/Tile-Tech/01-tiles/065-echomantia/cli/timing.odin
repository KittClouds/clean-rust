package main

import echo "../src"
import hidden "../world"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:time"

BATCHES :: 400

Bench :: struct {
	wave:            [64]i64,
	rx:              [31]i32,
	chips:           [31]i8,
	score:           [31]i32,
	series:          [16]u16,
	poly:            [echo.MAX_SERIES + 1]u16,
	rook:            hidden.World,
	cube_chart:      echo.Echo_Chart_1216,
	room_chart:      echo.Echo_Chart_1216,
	torus, cut:      hidden.World,
	torus_chart:     echo.Echo_Chart_1216,
	thread:          echo.Echo_Thread,
	sink:            u64,
}

Op :: struct {
	name:   string,
	repeat: int, // calls per timed batch
	call:   proc(b: ^Bench),
}

// Times each operation in batches. The simulated world's own work is included where a probe is part of the operation.
timing :: proc(dir: string) -> int {
	b := new(Bench)
	defer free(b)
	for &x, i in b.wave {
		x = i64(i * i) - 900
	}
	b.chips = echo.mls31()
	for c, i in b.chips {
		b.rx[(i + 12) % 31] = 256 * i32(c) + i32(i)
	}
	b.rook = hidden.rook()
	cube := hidden.cube(6)
	port := hidden.world_port(&cube)
	unused: [16]u16
	port.emit_linear_mod(port.ctx, 0, 0, .LINEAR, b.series[:], unused[:])
	echo.chart_acquire(port, 0, &b.cube_chart, &b.thread)
	rooms := hidden.join_rooms(hidden.box(4, 8, 1, true), hidden.box(4, 8, 1, true), 3, 9)
	echo.chart_acquire(hidden.world_port(&rooms), 0, &b.room_chart, &b.thread)
	b.torus = hidden.box(4, 4, 1, true)
	echo.chart_acquire(hidden.world_port(&b.torus), 0, &b.torus_chart, &b.thread)
	b.cut = b.torus
	hidden.toggle(&b.cut, 5, 6)

	ops := [?]Op {
		{"WHT64", 2000, proc(b: ^Bench) {
			echo.wht64(&b.wave)
			for &x in b.wave {
				x &= 0xffff
			}
			b.sink ~= u64(b.wave[5])
		}},
		{"MLS31_MATCH", 1000, proc(b: ^Bench) {
			lag, _ := echo.mls31_match(&b.rx, &b.chips, &b.score)
			b.rx[lag] += 1
		}},
		{"BM257_16", 1000, proc(b: ^Bench) {
			b.sink += u64(echo.berlekamp_massey_257(b.series[:], &b.poly))
		}},
		{"HADAMARD_2PT", 1000, proc(b: ^Bench) {
			reading: echo.Aperture_Reading
			b.sink ~= echo.aperture_read(hidden.world_port(&b.rook), .HADAMARD_2PT, 0, &b.thread, &reading).echo_digest
		}},
		{"PARTIAL_CUBE_64", 10, proc(b: ^Bench) {
			b.sink ~= echo.chart_embed_partial_cube(&b.cube_chart, &b.thread).echo_digest
		}},
		{"FIEDLER_64", 2, proc(b: ^Bench) {
			best, _ := echo.chart_find_bottleneck(&b.room_chart, &b.thread)
			b.sink ~= best.side
		}},
		{"MORPHO_CUT", 50, proc(b: ^Bench) {
			chart := b.torus_chart
			b.sink ~= echo.chart_revise_local(hidden.world_port(&b.cut), &chart, &b.thread).echo_digest
		}},
	}
	s := strings.builder_make()
	defer strings.builder_destroy(&s)
	fmt.sbprint(&s, "{")
	for op, i in ops {
		samples: [BATCHES]i64
		for round in -20 ..< BATCHES {
			start := time.tick_now()
			for _ in 0 ..< op.repeat {
				op.call(b)
			}
			spent := time.duration_nanoseconds(time.tick_since(start))
			if round >= 0 {
				samples[round] = spent * 1000 / i64(op.repeat)
			}
		}
		slice.sort(samples[:])
		p50, p95 := samples[BATCHES / 2], samples[BATCHES * 95 / 100]
		fmt.sbprintf(&s, "%s\n\"%s\":{{\"p50_ps\":%d,\"p95_ps\":%d}}", "," if i > 0 else "", op.name, p50, p95)
		fmt.printfln("%s p50=%dps p95=%dps", op.name, p50, p95)
	}
	fmt.sbprintf(&s, ",\n\"sink_is_zero\":%v}}\n", b.sink == 0)
	path, _ := filepath.join({dir, "echomantia_timing.json"}, context.temp_allocator)
	return 0 if os.write_entire_file(path, s.buf[:]) == nil else 2
}
