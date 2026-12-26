package holotsugi

// Eight sheets on the same 64 cells. A cell now holds a byte, and the sheets hold eight bytes together.
Eight :: distinct [8]Sheet

sow_eight :: proc "contextless" (values: [8]u8) -> (e: Eight) {
	for v, i in values { e[i] = sow(v) }
	return
}

regrow_eight :: proc "contextless" (e: Eight, lost: Cells) -> (whole: Eight, still_lost: Cells) {
	for s, i in e { whole[i], still_lost, _ = regrow(s, lost) }
	return
}

recognise_eight :: proc "contextless" (e: Eight, lost: Cells = 0) -> (values: [8]u8, clear: bool) {
	clear = true
	for s, i in e {
		ok: bool
		values[i], _, ok = recognise(s, lost)
		clear &= ok
	}
	return
}
