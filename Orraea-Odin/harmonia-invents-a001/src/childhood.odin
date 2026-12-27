package harmonia_invents

import ha "../../harmonia/src"

// What a child writes into her notebook: recipes that the world approved in several lives. Two recipes are the same if they do
// the same to neighbours of different sizes. The shortest wording is kept.

OFTEN :: #config(OFTEN, 10)

Notebook :: struct {
	page: [dynamic]Page,
}
Page :: struct {
	recipe: Recipe,
	does:   u64,
	lives:  int,
}

does :: proc "contextless" (r: ^Recipe) -> (h: u64) {
	d := ha.dice_from(4242)
	h = 5
	for w in ([]int{13, 16, 32, 64}) {
		before := u64(0)
		for t in 0 ..< 24 {
			now := (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(w)
			h = stir(h, see(r, now, before, 100 + t, w))
			before = now
		}
	}
	return
}

note :: proc(n: ^Notebook, g: ^Glasses) {
	for &r in g.recipe[:g.n] {
		h := does(&r)
		page: ^Page
		for &p in n.page { if p.does == h { page = &p } }
		if page == nil {
			append(&n.page, Page{r, h, 0})
			page = &n.page[len(n.page) - 1]
		}
		page.lives += 1
		if r.n < page.recipe.n { page.recipe = r }
	}
}

// The recipes that helped most often come first; at most `most` of them.
album_from :: proc(n: ^Notebook, most: int) -> (a: Album) {
	plain := PLAIN_GLASS
	rest := does(&plain)
	taken: map[u64]bool
	defer delete(taken)
	for a.n < min(most, len(a.recipe)) {
		top: ^Page
		for &p in n.page { if p.lives >= OFTEN && p.does != rest && !taken[p.does] && (top == nil || p.lives > top.lives) { top = &p } }
		if top == nil { break }
		taken[top.does] = true
		a.recipe[a.n] = top.recipe
		a.n += 1
	}
	return
}
