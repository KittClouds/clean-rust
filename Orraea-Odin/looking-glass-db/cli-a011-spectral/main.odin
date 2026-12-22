package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import lg "../src"

// Dedicated Spectral Quantizer / Compressed RDR / Multi-Space Belnap / Dwell RRF CLI
// for looking-glass-db-a011. Deterministic JSON receipt on stdout (no timings!),
// optional timings to --timing-out <path>.

Deterministic_Receipt :: struct {
	schema:                   string,
	campaign:                 string,
	attempt:                  string,
	authority:                string,
	scientific_qualification: string,
	status:                   bool,
	failure_stage:            u32,
	device:                   string,
	spans:                    u32,
	judged_queries:           u32,
	abstention_probes:        u32,
	gemma_quant:              lg.A011_Quant_Report,
	jina_quant:               lg.A011_Quant_Report,
	compressed_rdr:           lg.A011_Compressed_RDR_Report,
	multispace_summary:       MS_Summary,
	abst_probes:              []lg.A011_MultiSpace_Probe,
	bottom_judged:            []lg.A011_MultiSpace_Probe,
	dwell_rrf:                lg.A011_Dwell_RRF_Report,
}

MS_Summary :: struct {
	gemma_hits_at10:      u32,
	jina_hits_at10:       u32,
	joined_rrf_hits_at10: u32,
	judged_total:         u32,
	mean_rbo_judged:      f64,
	mean_rbo_abst:        f64,
	rbo_vac_hat_all24:    f64,
	comb_vac_hat_all24:   f64,
	abst_caught_rbo:      u32,
	abst_caught_comb:     u32,
	false_abst_rbo:       u32,
	false_abst_comb:      u32,
}

Timing_Sidecar :: struct {
	schema:        string,
	device:        string,
	seconds_total: f64,
}

arg_val :: proc(flag: string) -> (string, bool) {
	for i in 1..<len(os.args) - 1 {
		if os.args[i] == flag do return os.args[i + 1], true
	}
	return "", false
}

main :: proc() {
	out_dir, ok_d := arg_val("--output-dir")
	if !ok_d {
		fmt.eprintln("usage: looking-glass-db-a011-cli --output-dir <dir> [--timing-out <json>]")
		os.exit(1)
	}
	res := new(lg.A011_Receipt)
	defer { lg.a011_receipt_destroy(res); free(res) }
	lg.a011_run_full_suite(out_dir, res)

	ms := &res.multispace
	det := Deterministic_Receipt{
		schema                   = "looking-glass-db-a011-spectral-receipt-v1",
		campaign                 = "ginger-kitsune-odin-lab-v01",
		attempt                  = "looking-glass-db-a011",
		authority                = "proposed",
		scientific_qualification = "HOLD",
		status                   = res.status,
		failure_stage            = res.failure_stage,
		device                   = res.device,
		spans                    = res.spans,
		judged_queries           = res.judged_queries,
		abstention_probes        = res.abstention_probes,
		gemma_quant              = res.gemma_quant,
		jina_quant               = res.jina_quant,
		compressed_rdr           = res.compressed_rdr,
		multispace_summary       = MS_Summary{
			gemma_hits_at10      = ms.gemma_hits_at10,
			jina_hits_at10       = ms.jina_hits_at10,
			joined_rrf_hits_at10 = ms.joined_rrf_hits_at10,
			judged_total         = ms.judged_total,
			mean_rbo_judged      = ms.mean_rbo_judged,
			mean_rbo_abst        = ms.mean_rbo_abst,
			rbo_vac_hat_all24    = ms.rbo_vac_hat_all24,
			comb_vac_hat_all24   = ms.comb_vac_hat_all24,
			abst_caught_rbo      = ms.abst_caught_rbo,
			abst_caught_comb     = ms.abst_caught_comb,
			false_abst_rbo       = ms.false_abst_rbo,
			false_abst_comb      = ms.false_abst_comb,
		},
		abst_probes              = ms.abst_probes[:int(ms.abst_probe_cnt)],
		bottom_judged            = ms.bottom_judged[:int(ms.bottom_judged_cnt)],
		dwell_rrf                = res.dwell_rrf,
	}
	data, err := json.marshal(det, {pretty = true})
	if err != nil { fmt.eprintln("json marshal failed"); os.exit(1) }
	defer delete(data)
	fmt.println(string(data))

	if timing_path, ok_t := arg_val("--timing-out"); ok_t {
		ts := Timing_Sidecar{
			schema        = "looking-glass-db-a011-timing-sidecar-v1",
			device        = res.device,
			seconds_total = res.seconds_total,
		}
		tb, terr := json.marshal(ts, {pretty = true})
		if terr == nil {
			_ = os.write_entire_file(timing_path, tb)
			delete(tb)
		}
	}
	if !res.status do os.exit(1)
}
