package wave4_autogenesis

// ============================================================================
// Wave IV (H07 · AUTOGENESIS + Complete 10-Attack Red Adversarial Matrix)
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import sh "../shared"

H7_Regulator_Mode :: enum u8 {
	S0_SCRIPTED_CONDUCTOR   = 0, // Rigid scripted schedule (breaks on asynchronous faults / famine)
	S1_ASYNC_UNREGULATED    = 1, // Unregulated asynchronous minds (triggers runaway junk & damaged-conf lock-in)
	S2_AUTOGENESIS_REGULATED = 2, // Zero conductor: local evidence, FORAGE/HOMEO/CREDIT/ACT/HOLO/SL native control
}

H7_Mode_Score :: struct {
	mode:                 H7_Regulator_Mode,
	final_task_acc_pm:    u32,
	async_shift_acc_pm:   u32,
	starvation_ok_pm:     u32, // Red #9: bounded probes under tight resource famine
	damaged_conf_safe_pm: u32, // Red #6: refuses wrong crystallization when confidence counter corrupted
	self_regulated_pm:    u32, // zero external phase signals used
	total_probes:         u64,
	budget_violations:    u32,
	lerr:                 u64,
	ops:                  u64,
}

H7_Red_Attack_Row :: struct {
	id:          u32, // 1..10 matching Lacey's 10-row Red attack table
	name:        string,
	target_fail: string,
	baseline_pm: u32,
	defended_pm: u32,
	delta_pm:    i64,
	repelled:    bool,
}

H7_Report :: struct {
	modes:             [3]H7_Mode_Score,
	red_matrix:        [10]H7_Red_Attack_Row,
	async_beats_script: bool,
	reg_beats_unreg:   bool,
	all_10_red_held:   bool,
	zero_budget_viol:  bool,
	gate:              sh.Disposition,
}
