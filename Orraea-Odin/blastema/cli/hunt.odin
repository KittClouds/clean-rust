package main

import nm "../../nemesis/src"
import bl "../src"
import "core:mem"
import "core:slice"
import "core:sync"
import "core:thread"

THREADS :: 4
KEEP :: 32

run_threads :: proc(s: ^$S, f: proc(s: ^S)) {
	ts: [THREADS]^thread.Thread
	for &t in ts { t = thread.create_and_start_with_poly_data(s, f, context) }
	for t in ts { thread.destroy(t) }
}

// Every different machine of up to four steps for inputs 0 to 8, one program for each, as Nemesis counts them.
take_census :: proc(steps: int) -> []u64 {
	Shared :: struct {
		d:       nm.Domain,
		slots:   []nm.Slot,
		n, next: int,
		source:  []u64,
	}
	collect :: proc(slots: []nm.Slot) -> []u64 {
		out: [dynamic]u64
		for s in slots { if s.print != 0 { append(&out, s.code) } }
		slice.sort(out[:])
		return out[:]
	}
	s := Shared{d = nm.domain_of(.PARITY), slots = make([]nm.Slot, 1 << 24)}
	defer delete(s.slots)
	for n in 1 ..= steps {
		s.n, s.next = n, 0
		run_threads(&s, proc(s: ^Shared) {
			w := new(nm.Work)
			defer free(w)
			nm.work_start(w, s.d, s.slots)
			for {
				u := sync.atomic_add(&s.next, 1)
				if u >= nm.UNITS_PER_STEP { break }
				nm.census_unit(w, s.n, u)
			}
			assert(!w.full)
		})
	}
	s.source, s.next = collect(s.slots), 0
	defer delete(s.source)
	mem.zero_slice(s.slots)
	run_threads(&s, proc(s: ^Shared) {
		CHUNK :: 1024
		w := new(nm.Work)
		defer free(w)
		nm.work_start(w, s.d, nil)
		for {
			u := sync.atomic_add(&s.next, CHUNK)
			if u >= len(s.source) { break }
			for code in s.source[u:min(u + CHUNK, len(s.source))] {
				p, _ := nm.decode(code)
				print, _ := nm.machine_print(nm.program_table(w, p), &s.d)
				assert(nm.census_add(s.slots, print, code))
			}
		}
	})
	return collect(s.slots)
}

Scored :: struct {
	hits: int,
	code: u64,
}

better :: proc(a, b: Scored) -> bool { return a.hits > b.hits || (a.hits == b.hits && a.code < b.code) }

// The best KEEP of these programs on the herds, exactly: one is dropped only when it can no longer reach the last kept.
best_of :: proc(codes: []u64, herds: []bl.Herd) -> (top: [KEEP]Scored) {
	Job :: struct {
		codes:  []u64,
		herds: []bl.Herd,
		next:   int,
		top:    [KEEP]Scored,
		m:      sync.Mutex,
	}
	j := Job{codes = codes, herds = herds}
	for &t in j.top { t = {0, max(u64)} }
	run_threads(&j, proc(j: ^Job) {
		CHUNK :: 256
		g := new(bl.Genome)
		defer free(g)
		g.n, g.slow = 1, 5
		own: [KEEP]Scored
		for &t in own { t = {0, max(u64)} }
		insert :: proc(top: ^[KEEP]Scored, s: Scored) {
			for t in top { if t.code == s.code { return } }
			if !better(s, top[KEEP - 1]) { return }
			i := KEEP - 1
			for ; i > 0 && better(s, top[i - 1]); i -= 1 { top[i] = top[i - 1] }
			top[i] = s
		}
		for {
			u := sync.atomic_add(&j.next, CHUNK)
			if u >= len(j.codes) { break }
			for code in j.codes[u:min(u + CHUNK, len(j.codes))] {
				g.jobs[0] = from_nemesis(code)
				hits := 0
				spare := len(j.herds) * bl.SIDE * bl.LIFE - max(own[KEEP - 1].hits, 1)
				for &h in j.herds {
					got := bl.herd_run(g, &h, nil, spare)
					if got < 0 { hits = 0; break }
					hits += got
					spare -= bl.SIDE * bl.LIFE - got
				}
				if hits > 0 { insert(&own, {hits, code}) }
			}
			sync.lock(&j.m)
			for s in own { if s.hits > 0 { insert(&j.top, s) } }
			own = j.top
			sync.unlock(&j.m)
		}
	})
	return j.top
}
