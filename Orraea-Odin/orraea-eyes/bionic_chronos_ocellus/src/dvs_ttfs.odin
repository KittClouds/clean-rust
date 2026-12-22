package bionic_chronos_ocellus

// ============================================================================
// Organ I · Frameless Log-Symmetric Integer DVS Contrast & HDR TTFS Encoder
// Zero floats, zero log(), zero exp(), zero frame-buffer polling.
// ============================================================================

import "core:math/bits"

DVS_Pixel_State :: struct {
	ref_intensity: u32,
	contrast_q8:   u16,
	initialized:   u8,
	pad0:          u8,
	stasis_skips:  u32,
	spike_count:   u32,
}

dvs_pixel_init :: proc "contextless" (st: ^DVS_Pixel_State, init_intensity: u32, contrast_q8: u16) {
	st.ref_intensity = init_intensity if init_intensity > 0 else 1
	st.contrast_q8 = contrast_q8
	st.initialized = 1
	st.pad0 = 0
	st.stasis_skips = 0
	st.spike_count = 0
}

// Pure integer multiplicative log-symmetric contrast test (exact ratio (256 + theta) / 256):
//   ON  (+1): I * 256 >= I_ref * (256 + theta_q8)
//   OFF (-1): I_ref * 256 >= I * (256 + theta_q8)
// Under global illumination scaling (I' = s*I, I_ref' = s*I_ref), `s` cancels identically!
dvs_step :: proc "contextless" (
	st:        ^DVS_Pixel_State,
	intensity: u32,
	tick:      u32,
	ch_x:      u16,
	ch_y:      u16 = 0,
	flags:     u8 = 0,
) -> (ev: Chronos_Event_16, emitted: bool) {
	if st.initialized == 0 {
		dvs_pixel_init(st, intensity, st.contrast_q8)
		return ev, false
	}
	i_cur := intensity if intensity > 0 else 1
	i_ref := st.ref_intensity if st.ref_intensity > 0 else 1
	scale_up := u64(256) + u64(st.contrast_q8)

	pol: i8 = 0
	if u64(i_cur) * 256 >= u64(i_ref) * scale_up {
		pol = 1
	} else if u64(i_ref) * 256 >= u64(i_cur) * scale_up {
		pol = -1
	}
	if pol == 0 {
		st.stasis_skips += 1
		return Chronos_Event_16{
			timestamp     = tick,
			channel_x     = ch_x,
			channel_y     = ch_y,
			polarity      = 0,
			flags         = flags,
			contrast_q8   = st.contrast_q8,
			ref_intensity = st.ref_intensity,
		}, false
	}
	st.ref_intensity = i_cur
	st.spike_count += 1
	return Chronos_Event_16{
		timestamp     = tick,
		channel_x     = ch_x,
		channel_y     = ch_y,
		polarity      = pol,
		flags         = flags,
		contrast_q8   = st.contrast_q8,
		ref_intensity = i_cur,
	}, true
}

// Pure integer pseudo-log2 (MSB + 8-bit mantissa) for HDR TTFS rank-order latency (zero log()!).
// Strictly monotone: I_a > I_b => log2_q8(I_a) >= log2_q8(I_b), and global scaling shifts rank evenly.
ttfs_log2_q8 :: #force_inline proc "contextless" (v: u32) -> u32 {
	if v == 0 {
		return 0
	}
	msb := u32(31) - u32(bits.count_leading_zeros(v))
	frac: u32 = 0
	if msb >= 8 {
		frac = (v >> (msb - 8)) & 0xFF
	} else {
		frac = (v << (8 - msb)) & 0xFF
	}
	return (msb << 8) | frac
}

// Encodes an intensity vector into exact TTFS rank-order (channel indices sorted brightest-first,
// deterministic lowest-channel tie break). Returns exact spike latency ticks (brighter fires first!).
ttfs_encode_rank_order :: proc "contextless" (
	intensities: []u32,
	out_order:   []u16,
	out_events:  []Chronos_Event_16,
) -> int {
	n := len(intensities)
	if n > len(out_order) || n > len(out_events) {
		return 0
	}
	for i in 0 ..< n {
		out_order[i] = u16(i)
	}
	// Deterministic stable insertion sort by descending exact intensity (preserves exact rank under scaling!).
	for i := 1; i < n; i += 1 {
		key_ch := out_order[i]
		key_val := intensities[key_ch]
		j := i - 1
		for j >= 0 {
			cur_ch := out_order[j]
			cur_val := intensities[cur_ch]
			if cur_val < key_val || (cur_val == key_val && cur_ch > key_ch) {
				out_order[j + 1] = cur_ch
				j -= 1
			} else {
				break
			}
		}
		out_order[j + 1] = key_ch
	}
	for rank in 0 ..< n {
		ch := out_order[rank]
		fl := EV_FLAG_TTFS_FIRST if rank == 0 else u8(0)
		out_events[rank] = Chronos_Event_16{
			timestamp     = u32(rank),
			channel_x     = ch,
			channel_y     = 0,
			polarity      = 1,
			flags         = fl,
			contrast_q8   = 0,
			ref_intensity = intensities[ch],
		}
	}
	return n
}
