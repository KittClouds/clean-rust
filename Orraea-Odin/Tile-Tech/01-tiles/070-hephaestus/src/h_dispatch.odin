package hephaestus

// ============================================================================
// HEPHAESTUS-a001 · H09 MERCURIUS Backend Dispatch Policy
// Reproducible, inspectable CPU/GPU selection with explicit fallback receipts.
// Zero `do` keyword.
// ============================================================================

Crossover_Thresholds :: struct {
	legion_min_pop:    u32,
	kernel_min_n:      u32,
}

DEFAULT_CROSSOVER :: Crossover_Thresholds{
	legion_min_pop = 4096,
	kernel_min_n   = 16384,
}

dispatch_select_backend :: proc(
	req: Dispatch_Request,
	gpu_available: bool,
	caps: ^Gpu_Caps_Atlas,
	est_vram_bytes: u64,
	thr := DEFAULT_CROSSOVER,
) -> (chosen: Backend_Mode, reason: string, fallback: string) {
	if req.backend_mode == .CPU_ONLY {
		return .CPU_ONLY, "PINNED_CPU_ONLY", ""
	}
	if req.backend_mode == .PARITY_AUDIT {
		if !gpu_available { return .CPU_ONLY, "PARITY_AUDIT_NO_GPU", "GPU_UNAVAILABLE" }
		return .PARITY_AUDIT, "PINNED_PARITY_AUDIT", ""
	}
	if req.backend_mode == .GPU_ONLY {
		if !gpu_available { return .CPU_ONLY, "GPU_ONLY_FAILED", "GPU_UNAVAILABLE_FALLBACK_CPU" }
		if req.mem_budget_bytes > 0 && est_vram_bytes > req.mem_budget_bytes {
			return .CPU_ONLY, "GPU_ONLY_BUDGET_EXCEEDED", "BUDGET_EXCEEDED_FALLBACK_CPU"
		}
		return .GPU_ONLY, "PINNED_GPU_ONLY", ""
	}
	// AUTO_MEASURED: inspectable threshold policy!
	if !gpu_available { return .CPU_ONLY, "AUTO_NO_GPU", "GPU_UNAVAILABLE" }
	if caps != nil && !caps.has_int64 && (req.kernel == .ARITH_U64_TEST || req.kernel == .BOOL_ANF_DERIV) {
		return .CPU_ONLY, "AUTO_MISSING_INT64", "NO_SHADER_INT64"
	}
	if req.mem_budget_bytes > 0 && est_vram_bytes > req.mem_budget_bytes {
		return .CPU_ONLY, "AUTO_BUDGET_GUARD", "BUDGET_EXCEEDED"
	}
	if req.kernel == .LEGION_POP_STEP && req.population_size >= thr.legion_min_pop {
		return .GPU_ONLY, "AUTO_GPU_ABOVE_LEGION_CROSSOVER", ""
	}
	if req.population_size >= thr.kernel_min_n {
		return .GPU_ONLY, "AUTO_GPU_ABOVE_KERNEL_CROSSOVER", ""
	}
	return .CPU_ONLY, "AUTO_CPU_BELOW_CROSSOVER", ""
}
