package metaplastica_a001

import "core:testing"

@(test)
test_metaplastica_all_5_crucibles :: proc(t: ^testing.T) {
	rep := run_metaplastica_a001()
	testing.expect(t, rep.core_bytes <= 65536, "Metaplastica_Core exceeded 64 KiB budget")
	testing.expect(t, rep.mp1.ok, "MP1 Masked Observation-Time Commutator failed")
	testing.expect(t, rep.mp2.ok, "MP2 Governance-Topology Commutator failed")
	testing.expect(t, rep.mp3.ok, "MP3 Blood-Brain Cladding Barrier failed")
	testing.expect(t, rep.mp4.ok, "MP4 Autonomous Developmental Law Discovery failed")
	testing.expect(t, rep.mp5.ok, "MP5 Orthogonal Null Commutator Control failed")
	testing.expect(t, rep.all_ok && rep.passed_cnt == 5, "METAPLASTICA-A001 expected 5/5 crucibles ok")
}

@(test)
test_metaplastica_determinism_and_conservation :: proc(t: ^testing.T) {
	r1 := run_metaplastica_a001()
	r2 := run_metaplastica_a001()
	testing.expect(t, r1.origin_root == r2.origin_root, "METAPLASTICA-A001 origin_root not deterministic")
	testing.expect(t, r1.mp2.gov_then_topo.max_ledger_err == 0 && r1.mp2.topo_then_gov.max_ledger_err == 0 && r1.mp2.interleaved.max_ledger_err == 0, "MP2 energy conservation drift non-zero")
	testing.expect(t, r1.mp3.clad_max_ledger_err == 0, "MP3 energy conservation drift non-zero")
}
