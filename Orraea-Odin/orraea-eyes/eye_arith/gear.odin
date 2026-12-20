package eye_arith

Gear_Stamp :: struct {
	mode:           Gear_Mode,
	calibration_id: u64,
}

gear_stamp_may_authorize_exact :: proc "contextless" (stamp: Gear_Stamp) -> bool {
	return stamp.mode == .Iron_Exact
}

gear_stamp_is_calibrated_razor :: proc "contextless" (stamp: Gear_Stamp) -> bool {
	return stamp.mode == .Razor_Conformal && stamp.calibration_id != 0
}
