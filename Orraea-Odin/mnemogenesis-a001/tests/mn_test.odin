package mnemogenesis_a001_test

import "core:testing"
import mn "../src"

@(test)
test_fp257_exact_divfree :: proc(t: ^testing.T) {
	for v := i64(-20000); v <= 20000; v += 1 {
		r := mn.fp257_reduce(v)
		exp := ((v % 257) + 257) % 257
		testing.expect_value(t, r, exp)
	}
}

@(test)
test_semantic_normalizer_disguises :: proc(t: ^testing.T) {
	// x + x == 2*x + 0, x << 2 == 4*x + 0, (x ^ 5) ^ 5 == 1*x + 0 on D3_BIT6
	d_add := mn.Expr_AST{domain = .D3_BIT6, len = 3}
	d_add.insts[0] = {op = .VAR_X}; d_add.insts[1] = {op = .VAR_X}; d_add.insts[2] = {op = .ADD}
	n_add := mn.expr_normalize(&d_add)
	exp2 := mn.make_affine_expr(.D3_BIT6, 2, 0)
	testing.expect(t, mn.expr_struct_eq(&n_add, &exp2), "x+x must normalize to 2*x+0")
	testing.expect(t, mn.expr_equiv_exhaustive(&n_add, nil, &d_add, nil), "normalized x+x must match exhaustively")

	d_shl := mn.Expr_AST{domain = .D3_BIT6, len = 2}
	d_shl.insts[0] = {op = .VAR_X}; d_shl.insts[1] = {op = .SHL2}
	n_shl := mn.expr_normalize(&d_shl)
	exp4 := mn.make_affine_expr(.D3_BIT6, 4, 0)
	testing.expect(t, mn.expr_struct_eq(&n_shl, &exp4), "x<<2 must normalize to 4*x+0")
	testing.expect(t, mn.expr_equiv_exhaustive(&n_shl, nil, &d_shl, nil), "normalized x<<2 must match exhaustively")
}

@(test)
test_premolt_and_tsugi_cbwa :: proc(t: ^testing.T) {
	testing.expect(t, size_of(mn.Mn_Organism) <= 65536, "organism must stay <= 64 KiB")
	rep := mn.mn_run_all()
	testing.expect(t, rep.all_ok, "all 5 MNEMOGENESIS arenas must pass")
	testing.expect_value(t, rep.a2.arms[2].reconstructed_ok, u32(64))
	testing.expect_value(t, rep.a4.fake_gen_promos, u32(0))
	testing.expect(t, rep.a5.cbwa_seal_ok && rep.a5.cbwa_tamper_caught && rep.a5.cbwa_broken_caught, "CBWA v2.5 crystal checks")
}
