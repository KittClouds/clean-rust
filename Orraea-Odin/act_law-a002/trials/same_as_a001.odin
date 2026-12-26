// Needs -collection:old=DIR where DIR/src is a copy of a001 with its package renamed act_law_old.
// The faster search against the sealed a001: same laws, same residual, on drawn worlds of one to three laws and noise.
package main
import old "old:src"
import al "../src"
import "core:fmt"
import "core:os"
import "core:time"
E: al.Ecology
O: old.Ecology
main :: proc() {
	r := al.Rng{0xABCD}
	bad := 0
	ta, tb: time.Duration
	for s in 0 ..< 160 {
		a: [al.CAP]al.Obs
		b: [al.CAP]old.Obs
		n := s & 3
		w := al.World{n_law = n}
		for k in 0 ..< n {w.laws[k] = al.world(al.below(&r, al.WORLDS)).laws[0]; w.laws[k].lo += i8(al.between(&r, -3, 3)); w.laws[k].b += i16(al.between(&r, -9, 9))}
		al.fill_noisy(&w, u64(s), &a)
		if s & 4 == 0 {al.fill_world(&w, u64(s), &a)}
		for o, i in a {b[i] = {x = o.x, ctx = o.ctx, y = o.y}}
		E, O = {}, {}
		al.observe(&E, a[:])
		old.observe(&O, b[:])
		t := time.tick_now()
		al.learn(&E); al.re_equilibrate_laws(&E); al.shelter_failed(&E)
		ta += time.tick_since(t)
		t = time.tick_now()
		old.learn(&O); old.re_equilibrate_laws(&O); old.shelter_failed(&O)
		tb += time.tick_since(t)
		same := E.n_active == O.n_active && E.e == O.e
		for k in 0 ..< E.n_active {same &= transmute(u64)E.active[k] == transmute(u64)O.active[k]}
		bad += int(!same)
	}
	fmt.printfln("same laws and residual as a001: %d of 160; time a001 %v, now %v", 160 - bad, tb, ta)
	os.exit(int(bad > 0))
}
