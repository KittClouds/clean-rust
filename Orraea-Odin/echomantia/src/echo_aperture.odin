package echomantia

import "core:math/bits"

SHELL_TICKS :: 4

Aperture_Reading :: struct {
	kind:   Aperture_Kind,
	status: Echo_Status,
	count:  int,
	words:  [MOMENTS]u64, // what came back, or the exact totals built from it
}

// The six ways of looking, in the order the comparison tries them.
@(rodata)
APERTURES := [6]Aperture_Kind{.LIN_1PT, .LIN_2PT, .NONLIN_1PT_SQ, .ZENO_UNIFORM, .ZENO_LOCALIZED, .HADAMARD_2PT}

lowest_port :: #force_inline proc "contextless" (mask: u64) -> u16 {
	return u16(bits.count_trailing_zeros(mask))
}

flash :: proc(port: Probe_Port, u: u16, billed: ^u32) -> (lit: u64, ok: bool) {
	if port.n_ports > MAX_PORTS || u >= port.n_ports {
		return 0, false
	}
	billed^ += 1
	lit, ok = port.emit_1hop_flash(port.ctx, u)
	inside := max(u64) >> (64 - port.n_ports)
	ok = ok && lit & ~inside == 0 && lit & (u64(1) << u) == 0
	return
}

aperture_read :: proc(port: Probe_Port, kind: Aperture_Kind, u: u16, thread: ^Echo_Thread, reading: ^Aperture_Reading) -> (r: Echo_Receipt_64) {
	reading^ = {
		kind = kind,
	}
	r.stage_op = .APERTURE
	r.aperture_kind = kind
	ok := aperture_words(port, kind, u, reading, &r.probes_billed)
	reading.status = .OK_EXACT if ok else .REFUSED_INVALID_PORT
	r.status = reading.status
	r.echo_digest = digest_u64(0, reading.words[:reading.count])
	#partial switch kind {
	case .ZENO_LOCALIZED:
		r.witness_a = u32(reading.words[3])
	case .HADAMARD_2PT:
		r.witness_a = u32(reading.words[1])
		r.witness_b = u32(reading.words[0])
	}
	receipt_seal(thread, &r)
	return
}

@(private)
aperture_words :: proc(port: Probe_Port, kind: Aperture_Kind, u: u16, reading: ^Aperture_Reading, billed: ^u32) -> bool {
	#partial switch kind {
	case .LIN_1PT, .LIN_2PT, .NONLIN_1PT_SQ:
		target := u
		if kind == .LIN_2PT {
			lit := flash(port, u, billed) or_return
			if lit == 0 {
				return false
			}
			target = lowest_port(lit)
		}
		a, b: [MOMENTS]u16
		law := Drive_Law.SQUARED if kind == .NONLIN_1PT_SQ else .LINEAR
		billed^ += 1
		port.emit_linear_mod(port.ctx, u, target, law, a[:], b[:]) or_return
		reading.count = MOMENTS
		for t in 0 ..< MOMENTS {
			reading.words[t] = u64(a[t])
		}
		return true

	case .ZENO_UNIFORM:
		reading.count = SHELL_TICKS
		billed^ += 1
		return port.emit_clamped_shell(port.ctx, u, .UNIFORM, u, reading.words[:SHELL_TICKS])

	case .ZENO_LOCALIZED:
		// Summing the return at every lit neighbour gives the trace of H^t, for H the graph between the neighbours.
		lit := flash(port, u, billed) or_return
		reading.count = SHELL_TICKS
		for rest := lit; rest != 0; rest &= rest - 1 {
			out: [SHELL_TICKS]u64
			billed^ += 1
			port.emit_clamped_shell(port.ctx, u, .LOCALIZED, lowest_port(rest), out[:]) or_return
			for t in 0 ..< SHELL_TICKS {
				reading.words[t] += out[t]
			}
		}
		return true

	case .HADAMARD_2PT:
		lit := flash(port, u, billed) or_return
		if lit == 0 {
			return false
		}
		billed^ += 1
		mass, interaction := port.emit_coincidence(port.ctx, u, lowest_port(lit)) or_return
		reading.count = 2
		reading.words[0], reading.words[1] = u64(mass), u64(interaction)
		return true
	}
	return false
}

// Looks at both worlds through each aperture in turn, then through one wave echo, and stops at the first
// difference. No difference is a refusal, not a claim that the worlds are the same. ISO_REFUSED is set only when both
// charts turn out to be the complete cube of the same dimension, which does prove that no probe can tell them apart.
discriminate :: proc(port_a, port_b: Probe_Port, u_a, u_b: u16, thread: ^Echo_Thread) -> (r: Echo_Receipt_64) {
	r.stage_op = .APERTURE
	r.status = .REFUSED_AMBIGUOUS_LABEL
	h := u64(0)
	quiet: Echo_Thread
	for kind in APERTURES {
		a, b: Aperture_Reading
		ra := aperture_read(port_a, kind, u_a, &quiet, &a)
		rb := aperture_read(port_b, kind, u_b, &quiet, &b)
		r.probes_billed += ra.probes_billed + rb.probes_billed
		r.aperture_kind = kind
		h = absorb(absorb(h, ra.echo_digest), rb.echo_digest)
		if a.status != .OK_EXACT || b.status != .OK_EXACT {
			r.status = .REFUSED_INVALID_PORT
			break
		}
		if a.words != b.words {
			r.status = .OK_EXACT
			break
		}
	}
	if r.status == .REFUSED_AMBIGUOUS_LABEL {
		r.aperture_kind = .WAVE_1D_OR_GRAPH
		lit_a, ok_a := flash(port_a, u_a, &r.probes_billed)
		lit_b, ok_b := flash(port_b, u_b, &r.probes_billed)
		wave_a, wave_b: [64]i32
		if ok_a && ok_b {
			spec := Wave_Spec{source = u_a, receiver = u_a, amplitude = 1024, law = .LEAPFROG, deg_shift = shift_for_degree(bits.count_ones(lit_a))}
			_, ok_a = port_a.emit_wave(port_a.ctx, spec, wave_a[:])
			spec.source, spec.receiver = u_b, u_b
			spec.deg_shift = shift_for_degree(bits.count_ones(lit_b))
			_, ok_b = port_b.emit_wave(port_b.ctx, spec, wave_b[:])
			r.probes_billed += 2
		}
		h = digest_i32(digest_i32(h, wave_a[:]), wave_b[:])
		if !ok_a || !ok_b {
			r.status = .REFUSED_INVALID_PORT
		} else if wave_a != wave_b {
			r.status = .OK_EXACT
		}
	}
	if r.status == .REFUSED_AMBIGUOUS_LABEL {
		chart_a, chart_b: Echo_Chart_1216
		ra := chart_acquire(port_a, u_a, &chart_a, &quiet)
		rb := chart_acquire(port_b, u_b, &chart_b, &quiet)
		r.probes_billed += ra.probes_billed + rb.probes_billed
		if ra.status == .OK_EXACT && rb.status == .OK_EXACT {
			chart_embed_partial_cube(&chart_a, &quiet)
			chart_embed_partial_cube(&chart_b, &quiet)
			if is_complete_cube(&chart_a) && is_complete_cube(&chart_b) && chart_a.chart_dim == chart_b.chart_dim {
				r.flags |= ECHO_FLAG_ISO_REFUSED
				r.chart_dim = chart_a.chart_dim
			}
		}
	}
	r.echo_digest = h
	receipt_seal(thread, &r)
	return
}

// The smallest shift with 2^shift >= degree.
shift_for_degree :: proc "contextless" (#any_int degree: int) -> (shift: u8) {
	for 1 << shift < degree {
		shift += 1
	}
	return
}
