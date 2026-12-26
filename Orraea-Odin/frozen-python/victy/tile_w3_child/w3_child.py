# Tile Omega-3 · Childhood & Cold-H Vault (ZERO sibling tile imports!)
from __future__ import annotations

from dataclasses import dataclass

from ..cold_h import read_and_verify_cold_pair, write_cold_pair
from ..victy_bus import bus


@dataclass
class W3_Child_State:
    capsule: bus.Childhood_Capsule_64


def w3_init(cap: bus.Childhood_Capsule_64) -> W3_Child_State:
    return W3_Child_State(capsule=cap.copy())


def w3_push_skill(cap: bus.Childhood_Capsule_64, s: int) -> None:
    if (cap.faculty_flags & 1) == 0:
        return
    lim = cap.skill_cap
    if lim <= 0:
        return
    if lim > 4:
        lim = 4
    n = min(lim, cap.skill_cnt)
    pos = -1
    for i in range(n):
        if cap.skill_slots[i] == s:
            pos = i
            break
    if pos >= 0:
        for i in range(pos, n - 1):
            cap.skill_slots[i] = cap.skill_slots[i + 1]
        cap.skill_slots[n - 1] = s
        return
    if n < lim:
        cap.skill_slots[n] = s
        cap.skill_cnt = n + 1
    else:
        for i in range(lim - 1):
            cap.skill_slots[i] = cap.skill_slots[i + 1]
        cap.skill_slots[lim - 1] = s
        cap.skill_cnt = lim


def w3_propose(st: W3_Child_State, frame: bus.Omega_Seam_Frame_64) -> bus.Omega_Tile_Proposal_64:
    return bus.Omega_Tile_Proposal_64(
        src_tile_id=bus.TILE_W3_CHILD,
        warp_gen=frame.warp_gen,
        bias_packed=st.capsule.bias_packed,
        faculty_flags=st.capsule.faculty_flags,
        skill_slots=list(st.capsule.skill_slots),
        skill_cnt=st.capsule.skill_cnt,
        flags=bus.VICTY_PROP_HAS_CAPS,
        cost_billed=0,
    )


def w3_commit_feedback(st: W3_Child_State, skill_push: int, inc_molt: bool) -> None:
    if skill_push != 0:
        w3_push_skill(st.capsule, skill_push)
    if inc_molt:
        st.capsule.molts += 1
    st.capsule.etho_events += 1
    st.capsule.ticks_trained += 1


def w3_cold_load(directory: str) -> tuple[bool, int, bus.Mother_Constitutional_State, bus.Childhood_Capsule_64, str, str, int, int, int]:
    lr = read_and_verify_cold_pair(directory)
    mm = bus.Mother_Constitutional_State.from_bytes(lr.mother_raw64)
    cc = bus.Childhood_Capsule_64.from_bytes(lr.capsule_raw64)
    ok = lr.ok and cc.policy_id == bus.VICTY_POLICY_ID
    return (
        ok,
        lr.envelope_abi,
        mm,
        cc,
        bus.victy_mother_sha256(mm).hex(),
        bus.victy_capsule_digest(cc).hex(),
        lr.reopen_payload_bytes,
        lr.reopen_payload_sha_checks,
        lr.max_live_handles,
    )


def w3_cold_write(directory: str, mother: bus.Mother_Constitutional_State, cap: bus.Childhood_Capsule_64) -> tuple[bytes, bytes, int, str]:
    built, man, abi = write_cold_pair(directory, cap.to_bytes(), mother.to_bytes())
    return built, man, abi, bus.victy_capsule_digest(cap).hex()
