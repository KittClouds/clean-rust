package chiasma_core

Lens_Fence :: struct {
	guard_mask:     u64,
	collapsed_mask: u64,
	authority_mark: u64,
}

// Upstream producers cannot rewrite protected distinctions, even with a matching mark.
lens_upstream_write_allowed :: proc "contextless" (fence: Lens_Fence, changed_mask, authority_mark: u64) -> bool {
	return authority_mark == fence.authority_mark && (changed_mask & fence.guard_mask) == 0
}

// Downstream consumers must refuse every query that depends on a collapsed distinction.
lens_downstream_query_allowed :: proc "contextless" (fence: Lens_Fence, requested_mask, authority_mark: u64) -> bool {
	return authority_mark == fence.authority_mark && (requested_mask & fence.collapsed_mask) == 0
}
