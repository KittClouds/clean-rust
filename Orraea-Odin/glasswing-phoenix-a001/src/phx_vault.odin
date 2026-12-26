package glasswing_phoenix_a001

// Ash-to-Phoenix Multi-Regime Crystal Vault (zero floats, zero heap alloc, zero raw buffer, zero `do`).
// Replaces TinyWingV5's 1-world `before` shelf (which evicts World A when World C arrives)
// with a deduplicated 128-crystal vault + 16-regime archive + streaming 64-tick recall probe.

import gw "../../glasswing-tempest-a002/src"

PHX_VAULT_CRYS_CAP   :: 128
PHX_VAULT_REGIME_CAP :: 16
PHX_REGIME_FEATS     :: 12

PHX_Regime_Entry :: struct {
	feat_ids:   [PHX_REGIME_FEATS]u8,
	feat_n:     u8,
	used_count: u8,
	last_epoch: u16,
	valid:      bool,
}

PHX_Crystal_Vault :: struct {
	crystals:    [PHX_VAULT_CRYS_CAP]gw.GW_Maj,      // 1,024 B (128 x 8 B crystals!)
	crys_use:    [PHX_VAULT_CRYS_CAP]u16,            //   256 B
	crys_n:      u16,
	regimes:     [PHX_VAULT_REGIME_CAP]PHX_Regime_Entry,
	regime_n:    u16,
	epoch:       u16,
	vault_hits:  u32,
	// Lightweight streaming recall probe: tracks linear M1 agreement of each archived regime on incoming stream
	// without storing any raw examples!
	probe_m1:    [PHX_VAULT_CRYS_CAP][gw.GW_L]i16,   // 2,560 B (correlation of vaulted crystal k with output j bit0)
	probe_ticks: u16,
}

phx_vault_reset :: proc "contextless" (v: ^PHX_Crystal_Vault) {
	v^ = {}
}

phx_vault_intern :: proc "contextless" (v: ^PHX_Crystal_Vault, m_in: gw.GW_Maj) -> int {
	m := m_in
	gw.gw_maj_fix(&m)
	if m.mask == 0 {
		return -1
	}
	for i in 0..<int(v.crys_n) {
		if gw.gw_maj_eq(v.crystals[i], m) {
			if v.crys_use[i] < 65535 {
				v.crys_use[i] += 1
			}
			return i
		}
	}
	if int(v.crys_n) < PHX_VAULT_CRYS_CAP {
		id := int(v.crys_n)
		v.crystals[id] = m
		v.crys_use[id] = 1
		v.crys_n += 1
		return id
	}
	// Evict least-used crystal slot if full
	ev := 0
	for i in 1..<PHX_VAULT_CRYS_CAP {
		if v.crys_use[i] < v.crys_use[ev] {
			ev = i
		}
	}
	v.crystals[ev] = m
	v.crys_use[ev] = 1
	return ev
}

// Archive a whole active feature bank (first <= 12 primary features) as a dormant regime in the vault.
phx_vault_archive_bank :: proc "contextless" (v: ^PHX_Crystal_Vault, bank: []gw.GW_Maj, n_in: int) {
	n := n_in if n_in < PHX_REGIME_FEATS else PHX_REGIME_FEATS
	if n < 3 {
		return
	}
	ids: [PHX_REGIME_FEATS]u8
	cnt := 0
	for i in 0..<n {
		id := phx_vault_intern(v, bank[i])
		if id >= 0 {
			dup := false
			for j in 0..<cnt {
				if int(ids[j]) == id {
					dup = true
				}
			}
			if !dup {
				ids[cnt] = u8(id)
				cnt += 1
			}
		}
	}
	if cnt < 3 {
		return
	}
	v.epoch += 1
	// Deduplicate against existing archived regimes (>= 80% overlap -> refresh existing entry)
	for ri in 0..<int(v.regime_n) {
		r := &v.regimes[ri]
		if !r.valid {
			continue
		}
		ov := 0
		for a in 0..<cnt {
			for b in 0..<int(r.feat_n) {
				if ids[a] == r.feat_ids[b] {
					ov += 1
					break
				}
			}
		}
		if ov * 5 >= cnt * 4 {
			r.last_epoch = v.epoch
			if r.used_count < 255 {
				r.used_count += 1
			}
			return
		}
	}
	slot := int(v.regime_n)
	if slot >= PHX_VAULT_REGIME_CAP {
		// Evict oldest least-used regime
		slot = 0
		for ri in 1..<PHX_VAULT_REGIME_CAP {
			if v.regimes[ri].last_epoch < v.regimes[slot].last_epoch {
				slot = ri
			}
		}
	} else {
		v.regime_n += 1
	}
	v.regimes[slot] = PHX_Regime_Entry{
		feat_ids   = ids,
		feat_n     = u8(cnt),
		used_count = 1,
		last_epoch = v.epoch,
		valid      = true,
	}
}

phx_vault_probe_reset :: proc "contextless" (v: ^PHX_Crystal_Vault) {
	v.probe_m1 = {}
	v.probe_ticks = 0
}

// Accumulate 1 tick of streaming correlation between vaulted crystals and incoming multi-output word y.
phx_vault_probe_observe :: proc "contextless" (v: ^PHX_Crystal_Vault, x: u32, y_word: u32) {
	cn := int(v.crys_n)
	if cn == 0 {
		return
	}
	ys: [gw.GW_L]i16
	for j in 0..<gw.GW_L {
		b0 := int((y_word >> uint(2 * j)) & 1)
		b1 := int((y_word >> uint(2 * j + 1)) & 1)
		// Mix both bits into signed correlation proxy (catches balanced, unbalanced, and XOR-parity!)
		ys[j] = i16(2 * (b0 ~ b1) - 1)
	}
	for k in 0..<cn {
		zk := i16(gw.gw_maj_eval_pm1(v.crystals[k], x))
		for j in 0..<gw.GW_L {
			v.probe_m1[k][j] += zk * ys[j]
		}
	}
	v.probe_ticks += 1
}

// Recall top-scoring vaulted crystals (from single best regime OR union of strongest vaulted crystals)
// into dst[0..GW_S]. Returns count recalled (0 if no vaulted regime clears SNR threshold).
phx_vault_try_recall :: proc "contextless" (v: ^PHX_Crystal_Vault, dst: ^[gw.GW_S]gw.GW_Maj) -> (recalled: int, best_regime: int) {
	if v.crys_n < 3 || v.probe_ticks < 32 {
		return 0, -1
	}
	cn := int(v.crys_n)
	cscore: [PHX_VAULT_CRYS_CAP]i32
	for k in 0..<cn {
		mx: i32 = 0
		for j in 0..<gw.GW_L {
			av := gw.gw_iabs32(i32(v.probe_m1[k][j]))
			if av > mx {
				mx = av
			}
		}
		cscore[k] = mx
	}
	// Score each archived regime by sum of its crystal peak correlations
	best_r := -1
	best_rs: i32 = 0
	for ri in 0..<int(v.regime_n) {
		r := &v.regimes[ri]
		if !r.valid || r.feat_n < 3 {
			continue
		}
		rs: i32 = 0
		hits := 0
		thresh := i32(v.probe_ticks) / 4 // >= 25% correlation magnitude
		for a in 0..<int(r.feat_n) {
			sc := cscore[r.feat_ids[a]]
			rs += sc
			if sc >= thresh {
				hits += 1
			}
		}
		// Require at least 3 crystals showing genuine correlation above noise floor
		if hits >= 3 && rs > best_rs {
			best_rs = rs
			best_r = ri
		}
	}
	if best_r < 0 {
		return 0, -1
	}
	r := &v.regimes[best_r]
	dn := 0
	for a in 0..<int(r.feat_n) {
		if dn >= gw.GW_S {
			break
		}
		dst[dn] = v.crystals[r.feat_ids[a]]
		dn += 1
	}
	// Fill remaining slots (up to 24) with any other high-scoring vaulted crystals (supports partial reuse A u B!)
	thresh_extra := i32(v.probe_ticks) / 3
	for k in 0..<cn {
		if dn >= gw.GW_S {
			break
		}
		if cscore[k] < thresh_extra {
			continue
		}
		m := v.crystals[k]
		dup := false
		for i in 0..<dn {
			if gw.gw_maj_eq(dst[i], m) {
				dup = true
				break
			}
		}
		if !dup {
			dst[dn] = m
			dn += 1
		}
	}
	v.vault_hits += 1
	v.epoch += 1
	r.last_epoch = v.epoch
	if r.used_count < 255 {
		r.used_count += 1
	}
	return dn, best_r
}

// Single-output polymorphic skill vault (for MetaWing / PolyCrystal multi-world return tests).
PHX_Single_Vault :: struct {
	crystals:  [32]PHX_Poly_Crystal,
	flips:     [32]i8,
	scores:    [32]i16,
	n:         u8,
	hits:      u32,
}

phx_sv_reset :: proc "contextless" (sv: ^PHX_Single_Vault) {
	sv^ = {}
}

phx_sv_add :: proc "contextless" (sv: ^PHX_Single_Vault, c: ^PHX_Poly_Crystal, fl: i8) {
	for i in 0..<int(sv.n) {
		if phx_pc_eq(&sv.crystals[i], c) {
			sv.flips[i] = fl
			return
		}
	}
	if int(sv.n) < 32 {
		sv.crystals[sv.n] = c^
		sv.flips[sv.n] = fl
		sv.n += 1
	}
}
