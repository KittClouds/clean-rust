package pantheon_r3

// ============================================================================
// PANTHEON-R3-a001 · All 4 Structural Isomers over frozen prismatic + echomantia
// Strict black-box access ONLY through R3_Sensor_Port (world_peeks == 0).
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

import echo "../../../../echomantia/src"
import pr "../../../../prismatic/src"

R3_Run_Result :: struct {
	status:       R3_Status,
	flags:        u16,
	cal_probes:   u32,
	echo_probes:  u32,
	chart_dim:    u16,
	t_diff_audit: u16,
	audit_caught: u16,
}

// Run one of the 4 structural isomers against a black-box R3_Sensor_Port.
// Caller supplies obs, scratch, chart, and echo_thread (ZERO heap allocations!).
r3_run_isomer :: proc(
	port: R3_Sensor_Port,
	isomer: R3_Isomer,
	k_faults: int,
	obs: ^pr.Observer,
	scratch: ^pr.Fault_Scratch,
	chart: ^echo.Echo_Chart_1216,
	echo_th: ^echo.Echo_Thread,
) -> (res: R3_Run_Result) {
	n := int(port.n_ports)
	if n <= 0 || n > echo.MAX_PORTS {
		res.status = .REFUSED_CONTRACT
		return res
	}
	chart^ = {}
	chart.n_ports = port.n_ports
	chart.origin_port = 0

	probes: [64]u64
	unk: [64]u8

	if isomer == .ECHO_ONLY {
		// Constituent 1 alone: raw single-bit readings without bias/fault calibration
		for u in 0 ..< n {
			lit: u64 = 0
			for v in 0 ..< n {
				rd, ok := port.read_affine_probe(port.ctx, u16(u), u64(1) << uint(v), u16(v))
				res.cal_probes += 1
				if !ok { res.status = .REFUSED_CONTRACT; return res }
				if rd != 0 { lit |= u64(1) << uint(v) }
			}
			chart.adj[u] = lit
		}
		res.status = .SILENT_WRONG_CHART
		return res
	}

	use_sym := (isomer == .ISO_C_SYM_FEEDBK || isomer == .ISO_D_FULL_AUDIT)
	if use_sym { res.flags |= R3_FLAG_SYM_PRUNED }

	for u in 0 ..< n {
		m := 0
		if use_sym {
			for v in (u + 1) ..< n {
				unk[m] = u8(v)
				m += 1
			}
		} else {
			for v in 0 ..< n {
				unk[m] = u8(v)
				m += 1
			}
		}

		// Copy already-certified symmetric bits for v < u, diagonal A[u][u] = 0
		row: u64 = 0
		if use_sym {
			for v in 0 ..< u {
				if ((chart.adj[v] >> uint(u)) & 1) != 0 {
					row |= u64(1) << uint(v)
				}
			}
		}

		if m > 0 {
			np := r3_build_ft_probes(unk[:m], k_faults, probes[:])
			_ = pr.cal_init(obs, n)
			for pi in 0 ..< np {
				rd, ok := port.read_affine_probe(port.ctx, u16(u), probes[pi], u16(pi))
				res.cal_probes += 1
				if !ok { res.status = .REFUSED_CONTRACT; return res }
				_ = pr.cal_feed(obs, probes[pi], rd, 0, u8(pi))
			}
			for i in 0 ..< m {
				v := unk[i]
				ver := pr.aegis_decide(obs, u64(1) << uint(v), k_faults, scratch, 4096)
				if ver.outcome != .RESOLVED {
					res.status = .CAUGHT_OVERBUDGET_AEG
					return res
				}
				if ver.value != 0 {
					row |= u64(1) << uint(v)
				}
			}
		}
		chart.adj[u] = row
	}

	// ISO_D_FULL_AUDIT: 1 dual-prime origin launch compared against echomantia prediction!
	if isomer == .ISO_D_FULL_AUDIT {
		live257, live263, said257, said263: [echo.MOMENTS]u16
		res.echo_probes = 1
		if !port.emit_linear_mod(port.ctx, 0, live257[:], live263[:]) {
			res.status = .REFUSED_CONTRACT
			return res
		}
		echo.chart_predict_moments(chart, &said257, &said263)
		t_diff := 0
		for t_diff < echo.MOMENTS && live257[t_diff] == said257[t_diff] && live263[t_diff] == said263[t_diff] {
			t_diff += 1
		}
		if t_diff < echo.MOMENTS {
			res.flags |= R3_FLAG_ECHO_CAUGHT_SIL
			res.audit_caught = 1
			res.t_diff_audit = u16(t_diff)
			res.status = .CAUGHT_BY_ECHO_AUDIT
			return res
		}
		res.flags |= R3_FLAG_ECHO_AUDIT_PASSED
		chart.base_m257 = live257
		chart.base_m263 = live263
	}

	er := echo.chart_embed_partial_cube(chart, echo_th)
	if er.status == .OK_EXACT {
		res.flags |= R3_FLAG_CUBE_EMBEDDED
		res.chart_dim = er.chart_dim
		res.status = .OK_CERTIFIED_ISOMETRY
	} else {
		res.status = .OK_CALIBRATED_GRAPH
	}
	return res
}
