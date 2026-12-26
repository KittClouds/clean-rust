package pantheon_r4

// ============================================================================
// PANTHEON-R4-a001 · Packet Encode + All 5 Isomers / Ablations
//   LST_ONLY         : raw unpack -> lst_tick (unprotected)
//   PALADIN_LST      : BCH64 -> lst_tick (blind to wt-4/wt-6 silent bypasses)
//   PALINDROMIA_LST  : Palindromia verify -> lst_tick (drops 1..2b noise)
//   ISO_C_3TIER_DROP : BCH64 -> Palindromia verify -> drop bypasses -> lst_tick
//   ISO_D_3TIER_HEAL : BCH64 -> Palindromia verify -> radius-40 heal -> lst_tick
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

import pal "../../../../palindromia/src"
import lst "../../../../liquid_transducer-a003/src"

R4_PKT_ADDR_MASK :: u32(0x0F)
R4_PKT_LABEL_BIT :: u32(4)

r4_pack_pkt13 :: #force_inline proc "contextless" (addr: u8, label_bit: u8, seq_tag: u8) -> u32 {
	return (u32(addr) & 0x0F) | ((u32(label_bit) & 1) << 4) | (u32(seq_tag) << 5)
}

r4_unpack_pkt13 :: #force_inline proc "contextless" (pkt13: u32) -> (addr: u8, label_bit: u8, seq_tag: u8) {
	addr = u8(pkt13 & 0x0F)
	label_bit = u8((pkt13 >> 4) & 1)
	seq_tag = u8((pkt13 >> 5) & 0xFF)
	return addr, label_bit, seq_tag
}

// Encode a 13-bit packet (0..8191 < 12,870) through FEISTEL2X2 T=16 -> 6x64-bit BCH64 packet.
r4_encode_packet :: proc "contextless" (codec: ^R4_Bch_Codec, pkt13: u32) -> (blocks: [R4_BCH_BLOCKS]u64, ok: bool) {
	if pkt13 >= pal.ORIGIN_COUNT { return {}, false }
	planes, eok := pal.encode_origin(pkt13, .FEISTEL2X2, 16)
	if !eok { return {}, false }
	return r4_pack_pal_bch(codec, planes), true
}

R4_Decode_Out :: struct {
	pkt13:         u32,
	accepted:      bool,
	status:        R4_Status,
	flags:         u16,
	repaired_bits: u16,
	decode_dist:   u16,
	escalated:     bool,
}

// Decode one [6]u64 packet under the chosen isomer.
// `book` is caller-owned (len == pal.ORIGIN_COUNT == 12,870, ~402 KiB) and used ONLY on ISO_D escalations.
r4_decode_packet :: proc "contextless" (
	codec: ^R4_Bch_Codec,
	isomer: R4_Isomer,
	blocks: [R4_BCH_BLOCKS]u64,
	book: []pal.Planes,
) -> (out: R4_Decode_Out) {
	switch isomer {
	case .LST_ONLY:
		planes, _, _, pad_bad := r4_unpack_pal_bch(codec, blocks, false)
		if pad_bad { out.flags |= R4_FLAG_PAD50_CORRUPT }
		vr := pal.pal_verify_origin(planes, pal.VAULT_4X4, 8, .FEISTEL2X2, 16)
		if vr.status == .OK_ORIGIN_VALID {
			out.pkt13 = vr.origin_index
			out.accepted = true
			out.status = .OK_CLEAN
		} else {
			// Unprotected channel delivers raw extracted bits (no custody gate)
			orig := pal.reverse_planes(.FEISTEL2X2, planes, 16, 16)
			// Derive pseudo-addr/label from corrupted origin planes deterministically
			out.pkt13 = u32((orig[0] ~ orig[1] ~ orig[2] ~ orig[3]) & 0x1FFF)
			out.accepted = true
			out.status = .SILENT_WRONG_DELIVERED
		}
		return out

	case .PALADIN_LST:
		planes, rep, rej, pad_bad := r4_unpack_pal_bch(codec, blocks, true)
		out.repaired_bits = rep
		if rep > 0 { out.flags |= R4_FLAG_BCH_REPAIRED }
		if pad_bad { out.flags |= R4_FLAG_PAD50_CORRUPT }
		if rej || pad_bad {
			out.flags |= R4_FLAG_BCH_REJECTED
			out.status = .DROPPED_TAMPER_CAUGHT
			out.accepted = false
			return out
		}
		// Leave-one-out ablation: NO Tier-2 Palindromia verify!
		vr := pal.pal_verify_origin(planes, pal.VAULT_4X4, 8, .FEISTEL2X2, 16)
		if vr.status == .OK_ORIGIN_VALID {
			out.pkt13 = vr.origin_index
			out.accepted = true
			out.status = .OK_BCH_REPAIRED if rep > 0 else .OK_CLEAN
		} else {
			orig := pal.reverse_planes(.FEISTEL2X2, planes, 16, 16)
			out.pkt13 = u32((orig[0] ~ orig[1] ~ orig[2] ~ orig[3]) & 0x1FFF)
			out.accepted = true
			out.status = .SILENT_WRONG_DELIVERED
		}
		return out

	case .PALINDROMIA_LST:
		planes, _, _, pad_bad := r4_unpack_pal_bch(codec, blocks, false)
		if pad_bad {
			out.flags |= R4_FLAG_PAD50_CORRUPT
			out.status = .DROPPED_TAMPER_CAUGHT
			return out
		}
		vr := pal.pal_verify_origin(planes, pal.VAULT_4X4, 8, .FEISTEL2X2, 16)
		if vr.status == .OK_ORIGIN_VALID {
			out.pkt13 = vr.origin_index
			out.accepted = true
			out.status = .OK_CLEAN
		} else {
			out.status = .DROPPED_TAMPER_CAUGHT
		}
		return out

	case .ISO_C_3TIER_DROP:
		planes, rep, rej, pad_bad := r4_unpack_pal_bch(codec, blocks, true)
		out.repaired_bits = rep
		if rep > 0 { out.flags |= R4_FLAG_BCH_REPAIRED }
		if pad_bad { out.flags |= R4_FLAG_PAD50_CORRUPT }
		if rej || pad_bad {
			out.flags |= R4_FLAG_BCH_REJECTED
			out.status = .DROPPED_TAMPER_CAUGHT
			return out
		}
		vr := pal.pal_verify_origin(planes, pal.VAULT_4X4, 8, .FEISTEL2X2, 16)
		if vr.status == .OK_ORIGIN_VALID {
			out.pkt13 = vr.origin_index
			out.accepted = true
			out.status = .OK_BCH_REPAIRED if rep > 0 else .OK_CLEAN
			return out
		}
		out.flags |= R4_FLAG_PAL_CAUGHT_BYP
		out.status = .DROPPED_TAMPER_CAUGHT
		return out

	case .ISO_D_3TIER_HEAL:
		planes, rep, rej, pad_bad := r4_unpack_pal_bch(codec, blocks, true)
		out.repaired_bits = rep
		if rep > 0 { out.flags |= R4_FLAG_BCH_REPAIRED }
		if pad_bad { out.flags |= R4_FLAG_PAD50_CORRUPT }
		if !rej && !pad_bad {
			vr := pal.pal_verify_origin(planes, pal.VAULT_4X4, 8, .FEISTEL2X2, 16)
			if vr.status == .OK_ORIGIN_VALID {
				out.pkt13 = vr.origin_index
				out.accepted = true
				out.status = .OK_BCH_REPAIRED if rep > 0 else .OK_CLEAN
				return out
			}
			out.flags |= R4_FLAG_PAL_CAUGHT_BYP
		} else {
			out.flags |= R4_FLAG_BCH_REJECTED
		}
		// Escalate ONLY this packet to Tier-2 bounded radius-40 decode (caller-owned 402 KiB codebook).
		// When Tier-1 rejected or miscorrected (wt-4/wt-6), decode from raw extracted planes so
		// miscorrection doesn't add +2 Hamming error on top of the burst.
		raw_planes, _, _, _ := r4_unpack_pal_bch(codec, blocks, false)
		out.escalated = true
		_, dr := pal.pal_decode_bounded(raw_planes, .FEISTEL2X2, 16, pal.FEISTEL_T16_RADIUS, book)
		out.decode_dist = dr.decode_dist
		if dr.status == .REPAIRED_WITHIN_RADIUS || dr.status == .OK_ORIGIN_VALID {
			out.pkt13 = dr.origin_index
			out.accepted = true
			out.flags |= R4_FLAG_PAL_HEALED
			out.status = .OK_PAL_HEALED
		} else {
			out.status = .DROPPED_TAMPER_CAUGHT
		}
		return out
	}
	out.status = .REFUSED_CONTRACT
	return out
}

// Feed decoded packet into Tier-3 lst-a003 cell (dropped packets pass Lst_Label.NONE!).
r4_deliver_to_lst :: proc "contextless" (cell: ^lst.Lst_Cell_640, dec: R4_Decode_Out) -> (ev: lst.Lst_Event) {
	if !dec.accepted {
		_, _ = lst.lst_tick(cell, 0, .NONE)
		return .NONE
	}
	addr, lbit, _ := r4_unpack_pkt13(dec.pkt13)
	lbl: lst.Lst_Label = .ONE if lbit == 1 else .ZERO
	_, _ = lst.lst_tick(cell, addr, lbl)
	return cell.last.event
}
