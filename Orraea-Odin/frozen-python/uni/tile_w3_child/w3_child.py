# Tile Omega-3 · Childhood & Cold-H Vault (ZERO sibling tile imports!)
from __future__ import annotations

from dataclasses import dataclass

from ..cold_h import read_and_verify_cold_pair, write_cold_pair
from ..uni_bus import bus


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
        flags=bus.UNI_PROP_HAS_CAPS,
        cost_billed=0,
    )


def w3_commit_feedback(st: W3_Child_State, skill_push: int, inc_molt: bool) -> None:
    if skill_push != 0:
        w3_push_skill(st.capsule, skill_push)
    if inc_molt:
        st.capsule.molts += 1
    st.capsule.etho_events += 1
    st.capsule.ticks_trained += 1


def w3_cold_write(directory: str, mother: bus.Mother_Constitutional_State, cap: bus.Childhood_Capsule_64) -> tuple[bytes, bytes, int, str]:
    built, man, abi = write_cold_pair(directory, cap.to_bytes(), mother.to_bytes())
    return built, man, abi, bus.uni_capsule_digest(cap).hex()


def w3_cold_verify(directory: str, exp_mother: bus.Mother_Constitutional_State, exp_cap: bus.Childhood_Capsule_64) -> tuple[bool, bool, bool, int, int, int, int, str]:
    lr = read_and_verify_cold_pair(directory)
    mm = bus.Mother_Constitutional_State.from_bytes(lr.mother_raw64)
    cc = bus.Childhood_Capsule_64.from_bytes(lr.capsule_raw64)
    if cc.policy_id != bus.UNI_POLICY_ID:
        return False, False, False, 0, 0, 0, 0, ""
    m_ok = bus.uni_mother_sha256(mm) == bus.uni_mother_sha256(exp_mother)
    c_ok = bus.uni_capsule_digest(cc) == bus.uni_capsule_digest(exp_cap)
    ok = lr.ok and m_ok and c_ok
    return ok, m_ok, c_ok, lr.envelope_abi, lr.reopen_payload_bytes, lr.reopen_payload_sha_checks, lr.max_live_handles, bus.uni_capsule_digest(cc).hex()
