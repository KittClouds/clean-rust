package main
import kf "../src"
import "core:fmt"
main :: proc() {
	p := new(kf.Picture); a, b := new(kf.Sheet), new(kf.Sheet)
	r := u64(5)
	for &c in p { c = {u8(kf.rand(&r)), u8(kf.rand(&r)), u8(kf.rand(&r))} }
	kf.draw(p, a)
	// two partners, one number each, same change / different change; then the whole cells changed alike
	one, other, whole_, false_whole, n := 0, 0, 0, 0, 0
	for f in 0 ..< 200 { for i in 0 ..< 7 { for j in 0 ..< i { n += 1
		b^ = a^; b[kf.cell_of(f, i)].v[i] ~= 9; b[kf.cell_of(f, j)].v[j] ~= 9; e, _ := kf.heal(b); one += int(b^ == a^); false_whole += int(e == .WHOLE && b^ != a^)
		b^ = a^; b[kf.cell_of(f, i)].v[i] ~= 9; b[kf.cell_of(f, j)].v[j] ~= 8; kf.heal(b); other += int(b^ == a^)
		b^ = a^; for &v in b[kf.cell_of(f, i)].v { v ~= 9 }; for &v in b[kf.cell_of(f, j)].v { v ~= 9 }; kf.heal(b); whole_ += int(b^ == a^)
	} } }
	fmt.println("pairs", n, "one number same change healed", one, "called whole but other", false_whole, "different change healed", other, "whole cells same change healed", whole_)
	// a codeword change: four cells of a family changed so that it stays lawful = undetectable
	c := kf.cell_of(7, 0); b^ = a^; kf.paint(b, c, {b[c].v[0] ~ 1, b[c].v[1], b[c].v[2]}); d := 0
	for x, i in b { d += int(x != a[i]) }
	e, _ := kf.heal(b); fmt.println("lawful change touches cells", d, "end", e, "back", a^ == b^)
	// two random separate patches
	for k in ([5]int{8, 10, 12, 13, 14}) { ok := 0; for _ in 0 ..< 300 { b^ = a^; for _ in 0 ..< 2 { kf.hurt(b, .SCRIBBLE, kf.below(&r, 32), kf.below(&r, 32), k, k, &r) }; kf.heal(b); ok += int(a^ == b^) }; fmt.println("two scribbles of", k, ":", ok, "of 300") }
}
