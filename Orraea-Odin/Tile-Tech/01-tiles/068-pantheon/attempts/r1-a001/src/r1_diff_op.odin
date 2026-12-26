package pantheon_r1

// ============================================================================
// PANTHEON-R1-a001 · Differential Operator Adapter for walshveil.Wv_Operator
// Computes D(x) = A_live * x - A_chart * x with ZERO allocations.
// ============================================================================

import echo "../../../../echomantia/src"
import wv   "../../../../walshveil/src"

R1_Diff_Ctx :: struct {
	port:    ^R1_Port,
	chart:   ^echo.Echo_Chart_1216,
	scratch: ^R1_Scratch,
}

R1_Raw_Ctx :: struct {
	port: ^R1_Port,
}

r1_apply_chart_vec :: proc "contextless" (chart: ^echo.Echo_Chart_1216, x: []i64, y: []i64) {
	n := int(chart.n_ports)
	for u in 0 ..< n {
		sum: i64 = 0
		for rest := chart.adj[u]; rest != 0; rest &= rest - 1 {
			sum += x[r1_lowest_port(rest)]
		}
		y[u] = sum
	}
}

@(private)
r1_diff_eval :: proc "contextless" (ctx: rawptr, x, y: []i64) -> bool {
	dc := cast(^R1_Diff_Ctx)ctx
	if dc == nil || dc.port == nil || dc.chart == nil || dc.scratch == nil {
		return false
	}
	if dc.port.eval_linear_vec == nil {
		return false
	}
	n := int(dc.chart.n_ports)
	if len(x) != n || len(y) != n {
		return false
	}
	live := dc.scratch.live_y[:n]
	if !dc.port.eval_linear_vec(dc.port.probe.ctx, x, live) {
		return false
	}
	r1_apply_chart_vec(dc.chart, x, y)
	for i in 0 ..< n {
		y[i] = live[i] - y[i]
	}
	return true
}

@(private)
r1_diff_epoch :: proc "contextless" (ctx: rawptr) -> u64 {
	dc := cast(^R1_Diff_Ctx)ctx
	if dc == nil || dc.port == nil || dc.port.op_epoch == nil {
		return 0
	}
	return dc.port.op_epoch(dc.port.probe.ctx)
}

@(private)
r1_raw_eval :: proc "contextless" (ctx: rawptr, x, y: []i64) -> bool {
	rc := cast(^R1_Raw_Ctx)ctx
	if rc == nil || rc.port == nil || rc.port.eval_linear_vec == nil {
		return false
	}
	return rc.port.eval_linear_vec(rc.port.probe.ctx, x, y)
}

@(private)
r1_raw_epoch :: proc "contextless" (ctx: rawptr) -> u64 {
	rc := cast(^R1_Raw_Ctx)ctx
	if rc == nil || rc.port == nil || rc.port.op_epoch == nil {
		return 0
	}
	return rc.port.op_epoch(rc.port.probe.ctx)
}

r1_make_diff_op :: proc "contextless" (dc: ^R1_Diff_Ctx) -> wv.Wv_Operator {
	n := u32(dc.chart.n_ports)
	return wv.Wv_Operator{
		ctx = dc,
		contract = wv.Wv_Operator_Contract{
			revision = 1,
			dim      = n,
			caps     = {.LINEAR, .STATELESS},
			domain   = .SIGNED,
			in_bits  = 1,
			out_bits = 8,
		},
		eval  = r1_diff_eval,
		epoch = r1_diff_epoch,
	}
}

r1_make_raw_op :: proc "contextless" (rc: ^R1_Raw_Ctx, n_ports: u16) -> wv.Wv_Operator {
	return wv.Wv_Operator{
		ctx = rc,
		contract = wv.Wv_Operator_Contract{
			revision = 1,
			dim      = u32(n_ports),
			caps     = {.LINEAR, .STATELESS},
			domain   = .SIGNED,
			in_bits  = 1,
			out_bits = 8,
		},
		eval  = r1_raw_eval,
		epoch = r1_raw_epoch,
	}
}
