package lacey_a007_tests

import "core:testing"
import k7 "../src"
import zt2 "../../zeta-a002/zeta_tile_a002/src"

@(test)
test_19_donors_and_repaired_collat_masks :: proc(t: ^testing.T) {
	cnt, ok := k7.verify_all_19_donors()
	testing.expect_value(t, cnt, 19)
	testing.expect(t, ok, "all 19 live frozen Odin donors must verify")

	// Verify CE-M6-06 repair: ALL 5 non-evidence somatic modes emit nonzero uninvolved collateral!
	d := u64(1)
	testing.expect(t, k7.soma_collateral_mask(d, .Global_1, 0) != 0, "Global_1")
	testing.expect(t, k7.soma_collateral_mask(d, .Chrono_Band, 0) != 0, "Chrono_Band")
	testing.expect(t, k7.soma_collateral_mask(d, .Contiguous_8, 0) != 0, "Contiguous_8")
	testing.expect(t, k7.soma_collateral_mask(d, .Random_8, 0) != 0, "Random_8")
	testing.expect(t, k7.soma_collateral_mask(d, .Dep_Row_8, 0) != 0, "Dep_Row_8")
	testing.expect_value(t, k7.soma_collateral_mask(d, .Evid_Directed, 0), u64(0))
}

@(test)
test_k03_overlapping_safe_set_intersection :: proc(t: ^testing.T) {
	ct: zt2.Char_Tables; vt: zt2.Val_Tables
	zt2.char_tables_init(&ct); zt2.val_tables_init(&vt)
	n := 256
	origins := make([]u64, n); codes := make([]u8, zt2.OBS_FEAT_COUNT * n); b_idx := make([]u32, n); ss := make([]u8, n)
	defer delete(origins); defer delete(codes); defer delete(b_idx); defer delete(ss)
	for i := 0; i < n; i += 1 {
		origins[i] = u64(i + 1)
		ss[i] = k7.k03_safe_set_of(origins[i], &ct, &vt)
	}
	ws := zt2.Obs_Workspace{n = n, origins = origins, feat_codes = codes, b_idx = b_idx}
	zt2.obs_workspace_populate(&ws, &ct, &vt)
	// Test normal + adversarial 97 collision (idx 96 => origin 97!)
	r_norm := k7.k03_run_query(&ws, ss, &ct, &vt, 10, .Hier_Safe_Intersect)
	r_adv := k7.k03_run_query(&ws, ss, &ct, &vt, 96, .Hier_Safe_Intersect)
	testing.expect(t, r_norm.safe_ok || r_norm.refused, "must be safe or honestly refuse")
	testing.expect(t, r_adv.safe_ok || r_adv.refused, "adversarial 97 must be safe or honestly refuse")
}
