package tilewires_a002

// ============================================================================
// TILEWIRES-A002 · Native Animal Ablations & Immutable Anatomical Blueprints
//
// Operates directly over inherited `tw.TileChip` + `tw2_compile` (zero
// duplicate transport/fabric):
//   - `Tw2_Anatomy`: immutable ~1 KiB shareable wiring blueprint (vs 290 KiB
//     `TileChip` runtime), reusable across thousands of MORPHOLOGIA creatures!
//   - `tw2_ablate_organ`: organ removal (quiesce + detach from active mask).
//   - `tw2_sever`: connection removal (deletes wire + recompiles cleanly).
//   - `tw2_freeze_plasticity`: freezes learning while preserving pure queries.
//   - `tw2_set_delay`: timing perturbation + re-validates DRC (catches 0-loops!).
//   - `tw2_disable_repair`: disables autonomous repair (Holotsugi / Tubulina).
//   - `tw2_replace_organ`: swaps organ endpoint + re-validates DRC contracts.
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

import tw "../../tilewires/src"

// Immutable anatomical blueprint (~1,056 B vs 290,176 B TileChip!).
Tw2_Anatomy :: struct {
	name:    string,
	n_tiles: u16,
	n_wires: u16,
	wires:   [tw.TW_MAX_WIRES]tw.Wire_Spec,
}

tw2_capture_anatomy :: proc "contextless" (c: ^tw.TileChip) -> (a: Tw2_Anatomy) {
	a.name = c.name
	a.n_tiles = c.n_tiles
	a.n_wires = c.n_wires
	for i in u16(0) ..< c.n_wires { a.wires[i] = c.wires[i] }
	return a
}

tw2_instantiate :: proc "contextless" (c: ^tw.TileChip, a: ^Tw2_Anatomy, eps: []tw.Axon_Endpoint) -> bool {
	if len(eps) != int(a.n_tiles) { return false }
	tw.tw_init(c, a.name)
	for ep in eps {
		_, ok := tw.tw_add_tile(c, ep)
		if !ok { return false }
	}
	for i in u16(0) ..< a.n_wires {
		w := a.wires[i]
		if !tw.tw_wire(c, w.src, w.dst, w.kind, w.width, w.delay) { return false }
	}
	return tw2_compile(c)
}

// 1. Organ removal: quiesces endpoint & marks it dormant on live Axon_Fabric!
tw2_ablate_organ :: proc "contextless" (c: ^tw.TileChip, node: tw.Node_Id) -> bool {
	if node >= c.n_tiles { return false }
	ep := &c.tiles[node]
	if ep.on_ctl != nil { _ = ep.on_ctl(ep.user, .QUIESCE, c.fabric.node_gen[node]) }
	if h := tw2_ep_head(ep); h != nil { h.quiesced = true }
	c.fabric.active_mask &~= u16(1) << uint(node)
	return true
}

// 2. Connection removal: severs wire `(src -> dst)` and recompiles DRC!
tw2_sever :: proc "contextless" (c: ^tw.TileChip, src, dst: tw.Node_Id) -> (severed: bool, drc_ok: bool) {
	dst_i: u16 = 0
	for i in u16(0) ..< c.n_wires {
		w := c.wires[i]
		if w.src == src && w.dst == dst {
			severed = true
			continue
		}
		c.wires[dst_i] = w
		dst_i += 1
	}
	if !severed { return false, c.compiled }
	c.n_wires = dst_i
	c.compiled = false
	return true, tw2_compile(c)
}

// 3. Plasticity freeze: freezes learning on `node` while keeping pure read/predict alive!
tw2_freeze_plasticity :: proc "contextless" (c: ^tw.TileChip, node: tw.Node_Id, frozen: bool = true) -> bool {
	if node >= c.n_tiles { return false }
	h := tw2_ep_head(&c.tiles[node])
	if h == nil { return false }
	h.plastic_frozen = frozen
	return true
}

// 4. Timing perturbation: changes pipeline delay on `(src -> dst)` and re-runs DRC!
tw2_set_delay :: proc "contextless" (c: ^tw.TileChip, src, dst: tw.Node_Id, new_delay: u8) -> (found: bool, drc_ok: bool) {
	for i in u16(0) ..< c.n_wires {
		if c.wires[i].src == src && c.wires[i].dst == dst {
			c.wires[i].delay = new_delay
			found = true
		}
	}
	if !found { return false, c.compiled }
	c.compiled = false
	return true, tw2_compile(c)
}

// 5. Repair injury: disables autonomous self-mending/rewind on `node`!
tw2_disable_repair :: proc "contextless" (c: ^tw.TileChip, node: tw.Node_Id, disabled: bool = true) -> bool {
	if node >= c.n_tiles { return false }
	h := tw2_ep_head(&c.tiles[node])
	if h == nil { return false }
	h.repair_disabled = disabled
	return true
}

// 6. Organ replacement: swaps endpoint at `node` and re-runs DRC port + domain validation!
tw2_replace_organ :: proc "contextless" (c: ^tw.TileChip, node: tw.Node_Id, new_ep: tw.Axon_Endpoint) -> bool {
	if node >= c.n_tiles { return false }
	c.tiles[node] = new_ep
	c.compiled = false
	return tw2_compile(c)
}
