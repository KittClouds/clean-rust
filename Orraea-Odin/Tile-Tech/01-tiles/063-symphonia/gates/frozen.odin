package symphonia_gates

import sy "../src"

// Winners of the tuning rounds (receipts/TOURNAMENT-ROUND*.json), chosen on tuning seeds. Attempts 1 to 4 on the
// first evaluation block showed faults that led to repairs, so that block is spent; the final run uses a fresh one.
ENT :: sy.Ent_Rule{lo = 5, hi = 48, up = 3, down = 4, bar = 12, bar_dense = 6, keep = 12, gain = 3, loss = 4, drift = 1, sleep_after = 256, cap = 16, prior = true, grid = true}
EDGE_BASE :: u32(4)
ENT_OLD :: sy.Ent_Rule{lo = 5, hi = 48, up = 5, down = 1, bar = 20, keep = 12, gain = 3, loss = 4, cap = 63} // inherited weights
CP :: sy.Cp_Rule{up = 3, down = 4, cap = 16, bar = 8, explain = true}
CP_OLD :: sy.Cp_Rule{up = 4, down = 2, cap = 32, bar = 12, explain = false} // inherited weights
DISCORD :: sy.Discord_Config{ticks = 8, base = 0, pin = 8, polish = true}
GREEDY :: sy.Discord_Config{ticks = 0, base = 0, pin = 0, polish = true} // random start plus the same polish
BUS :: sy.Bus_Rule{gap = 3, echo = false, lock_at = 6, lose_at = 5}
BUS_ECHO :: sy.Bus_Rule{gap = 3, echo = true, lock_at = 6, lose_at = 5}
CHOIR :: sy.Choir_Rule{up = 2, down = 1, cap = 24, bind = 6, split = 6}
META :: sy.Meta_Rule{up = 2, down = 1, cap = 20, bind = 6, alarm = 8, grace = 48, decay_every = 64, contexts = true}
CD :: sy.Cd_Rule{slots = 8, slot_bits = 5, guard = 5, resend = 12, beat = 64, tenure = 4}
GAIN_MODE :: sy.Gain_Mode.LOCAL_DEGREE
GAIN_BASE :: u32(2)
CHROMA_TICKS :: 64
CHROMA_PIN :: i32(0)
