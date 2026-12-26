package holotsugi

import "core:math/bits"

// Ts with exactly one cell of w, named by their middle.
@(private)
once :: #force_inline proc "contextless" (w: u64) -> u64 {
	a, b, c, d := w, right(w), left(w), below(w)
	return (a ~ b ~ c ~ d) &~ (a & b | c & d | (a ~ b) & (c ~ d))
}

// The four Ts of a cell have their middles in the cell itself, left, right and above.
@(private)
of_my_ts :: #force_inline proc "contextless" (t: u64) -> u64 {
	return t | left(t) | right(t) | above(t)
}

// Lost cells come back from their neighbours. In every beat each T that misses one cell knows what it must be.
regrow :: proc "contextless" (s: Sheet, lost: Cells) -> (whole: Sheet, still_lost: Cells, beats: int) {
	w, gone := u64(s) &~ u64(lost), u64(lost)
	for gone != 0 {
		knows := once(gone)
		if knows == 0 { break }
		w |= of_my_ts(knows & u64(broken(Sheet(w)))) & gone
		gone &~= of_my_ts(knows)
		beats += 1
	}
	return Sheet(w), Cells(gone), beats
}

// Cells of which at least four, three or two Ts are broken.
suspects :: proc "contextless" (s: Sheet) -> [3]Cells {
	t := u64(broken(s))
	a, b, c, d := t, right(t), left(t), above(t)
	ab, cd, odd := a & b, c & d, (a ~ b) & (c ~ d)
	return {Cells(ab & cd), Cells(ab & cd | ab & (c ~ d) | cd & (a ~ b)), Cells(ab | cd | odd)}
}

// Wrong cells, found by the neighbours alone. The cells in the most broken Ts forget what they hold and regrow. If the sheet is
// not sound then, those in fewer broken Ts forget too.
doubt :: proc "contextless" (s: Sheet) -> (mended: Sheet, sound: bool) {
	if broken(s) == 0 { return s, true }
	for lost in suspects(s) {
		if lost == 0 { continue }
		w, gone, _ := regrow(s, lost)
		if gone == 0 && broken(w) == 0 { return w, true }
	}
	return s, false
}

// The other way, as a hologram is read: which of the 256 sheets does this one look like? Lost cells are not counted.
// clear is false when two are equally near. If it is true and 2 * wrong + lost <= SAFE, no other byte can be meant by anyone
// who damaged no more cells than that.
recognise :: proc "contextless" (s: Sheet, lost: Cells = 0) -> (value: u8, wrong: int, clear: bool) {
	wrong = 65
	for v in 0..<256 {
		n := int(bits.count_ones(u64(s ~ sow(u8(v))) &~ u64(lost)))
		if n < wrong { value, wrong, clear = u8(v), n, true } else if n == wrong { clear = false }
	}
	return
}
