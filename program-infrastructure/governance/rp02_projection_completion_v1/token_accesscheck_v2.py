"""Prospective documented access-semantics comparison; source-only until granted.

Exactly two sequential never-resumed synthetic children. No class46 query,
native token query, workload, filesystem access probe or privilege adjustment.
This compares observable access semantics; it does not prove a kernel status bit.
"""
import ctypes as C
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import threading
import time
import types

BASE = (r"C:\code land\clean-rust\program-infrastructure\governance"
        r"\rp02_projection_completion_v1")
SCRIPT = BASE + r"\token_accesscheck_v2.py"
DEPENDENCY = BASE + r"\token_diagnostic_v1.py"
DEPENDENCY_ID = "sha256:9c7a090a44742e30d76cb80c4f716911522266e64fd95384c4bc52ce08ce6fbb"
OUTPUT = r"C:\rp02-lpac-accesscheck-20261020-v2"
WRONG_SID = "S-1-15-2-4000000001-4000000002-4000000003-4000000004-4000000005-4000000006-4000000007"
SCHEMA = "RP02_LPAC_ACCESSCHECK_BINDING_V2"
MAX_QUERY = 65536


class Mapping(C.Structure):
    _fields_ = [(name, C.c_uint32) for name in ("read", "write", "execute", "all")]


def sha(raw):
    return "sha256:" + hashlib.sha256(raw).hexdigest()


def boot_read(path, maximum):
    with open(path, "rb") as stream:
        raw = stream.read(maximum + 1)
    if len(raw) > maximum:
        raise ValueError()
    return raw


def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError()
        result[key] = value
    return result


def load_frozen_dependency(raw):
    # Execute exactly the hash-verified bytes, without reopening source through
    # an import loader or creating __pycache__. The dependency's main is skipped.
    module = types.ModuleType("rp02_frozen_token_diagnostic_v1")
    module.__file__ = DEPENDENCY
    exec(compile(raw, DEPENDENCY, "exec"), module.__dict__)
    return module


def add_apis(v, w):
    advapi = C.WinDLL("advapi32.dll", use_last_error=True)
    w.token_duplicate = v.api(advapi, "DuplicateTokenEx", v.BOOL, v.HANDLE,
                              v.U32, C.POINTER(v.SecurityAttributes), v.I32,
                              v.I32, C.POINTER(v.HANDLE))
    w.map_mask = v.api(advapi, "MapGenericMask", None,
                       C.POINTER(v.U32), C.POINTER(Mapping))
    w.access_check = v.api(advapi, "AccessCheck", v.BOOL, v.PTR, v.HANDLE,
                           v.U32, C.POINTER(Mapping), v.PTR,
                           C.POINTER(v.U32), C.POINTER(v.U32),
                           C.POINTER(v.BOOL))
    w.sd_dacl = v.api(advapi, "GetSecurityDescriptorDacl", v.BOOL, v.PTR,
                      C.POINTER(v.BOOL), C.POINTER(v.PTR), C.POINTER(v.BOOL))


def facts(v, w, token, expected_sid, expected_user):
    details, values, valid = [], {}, True
    for class_id in (29, 21, 20, 31, 30, 25, 2, 3, 1):
        # v1's class21 DWORD minimum does not fit the observed BYTE result.
        # Here the actual returned width is checked before reading exactly it.
        if class_id == 21:
            detail = {"class_id": 21, "sizing_ok": False, "sizing_win32": 0,
                      "needed": 0, "read_ok": False, "read_win32": 0,
                      "returned": 0, "layout_valid": False}
            needed = v.U32()
            C.set_last_error(0)
            ok = w.query(token, 21, None, 0, C.byref(needed))
            detail.update(sizing_ok=bool(ok), sizing_win32=0 if ok else C.get_last_error(),
                          needed=needed.value)
            if needed.value in (1, 4):
                buffer = (v.U64 * 1)()
                returned = v.U32()
                C.set_last_error(0)
                ok = w.query(token, 21, buffer, needed.value, C.byref(returned))
                detail.update(read_ok=bool(ok), read_win32=0 if ok else C.get_last_error(),
                              returned=returned.value)
                if ok and returned.value in (1, 4) and returned.value <= needed.value:
                    value = int.from_bytes(C.string_at(C.addressof(buffer), returned.value), "little")
                    detail.update(layout_valid=True, scalar=value, scalar_byte_width=returned.value)
                    values[21] = value
            valid = valid and detail["layout_valid"]
            details.append(detail)
            continue
        detail, buffer, length = v.query(w, token, class_id)
        layout = buffer is not None
        if layout:
            address = C.addressof(buffer)
            if class_id in (29, 20):
                layout = length == 4
                if layout:
                    value = v.U32.from_address(address).value
                    detail["scalar"] = value
                    values[class_id] = value
            elif class_id in (31, 25, 1):
                pointer = v.PTR.from_address(address).value
                layout = v.contained_sid(w, buffer, length, pointer)
                detail["sid_valid"] = layout
                if class_id in (31, 1):
                    expected = expected_sid if class_id == 31 else expected_user
                    matched = bool(layout and w.equal_sid(pointer, expected))
                    detail["expected_package_sid_match" if class_id == 31 else "expected_user_sid_match"] = matched
                    values[class_id] = matched
                elif layout:
                    count = C.c_ubyte.from_address(pointer + 1).value
                    layout = count > 0
                    if layout:
                        rid = v.U32.from_address(pointer + 8 + 4 * (count - 1)).value
                        detail["integrity_rid"] = rid
                        values[25] = rid
            else:
                count = v.U32.from_address(address).value
                offset = v.Privileges.items.offset if class_id == 3 else v.Groups.items.offset
                item_size = C.sizeof(v.Privilege if class_id == 3 else v.SidAttributes)
                layout = count <= (128 if class_id == 3 else 256)
                layout = layout and (count == 0 or offset + count * item_size <= length)
                if layout and class_id != 3:
                    for i in range(count):
                        item = v.SidAttributes.from_address(address + offset + i * item_size)
                        if not v.contained_sid(w, buffer, length, item.sid):
                            layout = False
                            break
                detail["count"] = count
                if layout:
                    values[class_id] = count
            detail["layout_valid"] = layout
        else:
            detail["layout_valid"] = False
        valid = valid and layout
        details.append(detail)
    predicates = (values.get(29) == 1 and values.get(21) == 1 and values.get(20) == 0
                  and values.get(31) is True and values.get(1) is True and values.get(30) == 0
                  and 0 <= values.get(25, 0xFFFFFFFF) <= 4096
                  and 2 in values and 3 in values)
    return {"queries": details, "required_query_layouts_passed": bool(valid),
            "required_token_predicates_passed": bool(valid and predicates),
            "consistency_values": values}


def access_matrix(v, w, token, admin_sid_text, package_sid_text, lpac):
    # Owner and group are mandatory for AccessCheck. All descriptors represent
    # an artificial one-bit private object; no actual object ACL is modified.
    suffixes = ("", "(A;;0x1;;;S-1-15-2-1)",
                "(A;;0x1;;;" + package_sid_text + ")",
                "(A;;0x1;;;" + WRONG_SID + ")", None)
    expected = (False, not lpac, True, False, False)
    mapping = Mapping(1, 1, 1, 1)
    rows = []
    for index, suffix in enumerate(suffixes):
        descriptor = v.PTR()
        try:
            sddl = "O:" + admin_sid_text + "G:" + admin_sid_text + "D:P"
            if suffix is not None:
                sddl += "(A;;0x1;;;WD)" + suffix
            v.need(w.sd_parse(sddl, 1, C.byref(descriptor), None), 60)
            present, defaulted, dacl = v.BOOL(), v.BOOL(), v.PTR()
            v.need(w.sd_dacl(descriptor, C.byref(present), C.byref(dacl), C.byref(defaulted)), 62)
            if not present.value or not dacl:
                raise v.Failure(63)
            desired = v.U32(1)
            w.map_mask(C.byref(desired), C.byref(mapping))
            if desired.value != 1:
                raise v.Failure(61)
            privileges = (v.U64 * (MAX_QUERY // 8))()
            length, granted, decision = v.U32(MAX_QUERY), v.U32(0), v.BOOL(0)
            C.set_last_error(0)
            ok = w.access_check(descriptor, token, desired, C.byref(mapping), privileges,
                                C.byref(length), C.byref(granted), C.byref(decision))
            error = C.get_last_error()
            count = v.U32.from_address(C.addressof(privileges)).value if ok and length.value >= 8 else 0
            privilege_layout = bool(ok and 8 <= length.value <= MAX_QUERY and count <= 128
                                    and 8 + count * C.sizeof(v.Privilege) <= length.value)
            # A successful API call and an access denial are distinct results.
            access_allowed = bool(decision.value) if ok else None
            row_passed = bool(ok and privilege_layout and count == 0
                              and access_allowed is expected[index]
                              and granted.value == (1 if expected[index] else 0))
            rows.append({"descriptor_code": index + 1, "api_ok": bool(ok),
                         "api_win32": 0 if ok else error,
                         "decision_win32": error if ok and not decision.value else 0,
                         "access_allowed": access_allowed,
                         "granted_mask": granted.value if ok else None,
                         "expected_allowed": expected[index], "desired_mask": 1,
                         "dacl_present_nonnull": True, "empty_dacl": suffix is None,
                         "privilege_bytes": length.value, "privilege_layout_valid": privilege_layout,
                         "privileges_used_count": count if privilege_layout else None,
                         "row_passed": row_passed})
        finally:
            if descriptor:
                w.local_free(descriptor)
    return {"rows": rows, "matrix_passed": all(row["row_passed"] for row in rows)}


def one_child(v, w, binding, expected_sid, expected_user, descriptor, lpac):
    result = {"mode": "LPAC_OPT_OUT_1" if lpac else "APPCONTAINER_OPT_OUT_0",
              "child_created": False, "child_never_resumed": True,
              "owned_termination_confirmed": False, "stage": 0, "win32": 0,
              "primary_facts": {}, "impersonation_facts": {}, "access_matrix": {},
              "child_comparison_passed": False}
    job = None
    process = v.ProcessInfo()
    primary, impersonation, watchdog_handle = v.HANDLE(), v.HANDLE(), v.HANDLE()
    attrs_ready = False
    attrs_buffer = None
    stop = threading.Event()
    watchdog, watchdog_started = None, False
    watchdog_clean = True
    started = time.monotonic()
    security = v.SecurityAttributes(C.sizeof(v.SecurityAttributes), descriptor, 0)
    try:
        job = v.need(w.job_create(None, None), 30)
        limits = v.ExtendedLimits()
        limits.basic.flags = 0x2000 | 8 | 0x100 | 0x200 | 2 | 0x400
        limits.basic.active = 1
        limits.basic.process_time = 5 * 10_000_000
        limits.process_memory = limits.job_memory = 128 * 1024 * 1024
        v.need(w.job_set(job, 9, C.byref(limits), C.sizeof(limits)), 31)
        cpu, ui = v.CpuLimits(5, 2000), v.U32(511)
        v.need(w.job_set(job, 15, C.byref(cpu), C.sizeof(cpu)), 32)
        v.need(w.job_set(job, 4, C.byref(ui), C.sizeof(ui)), 33)
        attr_size = v.UPTR()
        C.set_last_error(0)
        first = w.attr_init(None, 3, 0, C.byref(attr_size))
        if first or C.get_last_error() != 122 or not 0 < attr_size.value <= MAX_QUERY:
            raise v.Failure(34)
        attrs_buffer = (v.U64 * ((attr_size.value + 7) // 8))()
        v.need(w.attr_init(attrs_buffer, 3, 0, C.byref(attr_size)), 35)
        attrs_ready = True
        capabilities = v.Capabilities(expected_sid, None, 0, 0)
        optout, child_policy = v.U32(1 if lpac else 0), v.U32(1)
        for key, value in ((0x20009, capabilities), (0x2000F, optout), (0x2000E, child_policy)):
            v.need(w.attr_set(attrs_buffer, 0, key, C.byref(value), C.sizeof(value), None, None), 36)
        startup = v.StartupEx()
        startup.startup.cb = C.sizeof(v.StartupEx)
        startup.attributes = C.cast(attrs_buffer, v.PTR)
        windows = C.create_unicode_buffer(32768)
        n = w.windows(windows, len(windows))
        if not 0 < n < len(windows):
            raise v.Failure(37)
        env = C.create_unicode_buffer("LOCALAPPDATA=" + v.CWD + "\0SystemRoot=" + windows.value
                                      + "\0TEMP=" + v.CWD + "\0TMP=" + v.CWD
                                      + "\0WINDIR=" + windows.value + "\0\0")
        command = C.create_unicode_buffer('"' + v.EXE + '"')
        v.need(w.create_process(v.EXE, command, C.byref(security), C.byref(security), 0,
                                0x00080000 | 4 | 0x400 | 0x08000000, env, v.CWD,
                                C.byref(startup.startup), C.byref(process)), 38)
        result["child_created"] = True
        v.need(w.assign(job, process.process), 39)
        v.need(w.duplicate(w.current(), job, w.current(), C.byref(watchdog_handle), 0, 0, 2), 40)

        def wall_bound():
            try:
                if not stop.wait(15):
                    w.job_kill(watchdog_handle, 125)
            except Exception:
                pass
            finally:
                w.close(watchdog_handle)

        watchdog = threading.Thread(target=wall_bound, daemon=True)
        watchdog.start()
        watchdog_started = True
        # Original token handle: TOKEN_QUERY | TOKEN_DUPLICATE only.
        v.need(w.open_token(process.process, 8 | 2, C.byref(primary)), 41)
        result["primary_facts"] = facts(v, w, primary, expected_sid, expected_user)
        # New handle: TOKEN_QUERY only, SecurityImpersonation, TokenImpersonation.
        C.set_last_error(0)
        ok = w.token_duplicate(primary, 8, C.byref(security), 2, 2, C.byref(impersonation))
        result["duplicate_token_api_ok"] = bool(ok)
        result["duplicate_token_api_win32"] = 0 if ok else C.get_last_error()
        if not ok:
            raise v.Failure(42, result["duplicate_token_api_win32"])
        result["impersonation_facts"] = facts(v, w, impersonation, expected_sid, expected_user)
        consistent = (result["primary_facts"]["required_token_predicates_passed"]
                      and result["impersonation_facts"]["required_token_predicates_passed"]
                      and result["primary_facts"]["consistency_values"]
                      == result["impersonation_facts"]["consistency_values"])
        result["primary_duplicate_consistency_passed"] = bool(consistent)
        result["access_matrix"] = access_matrix(v, w, impersonation, binding["broker_user_sid"],
                                                 binding["collector_appcontainer_sid"], lpac)
        result["child_comparison_passed"] = bool(
            result["primary_facts"]["required_token_predicates_passed"]
            and result["impersonation_facts"]["required_token_predicates_passed"]
            and consistent
            and result["access_matrix"]["matrix_passed"])
    except v.Failure as error:
        result.update(stage=error.stage, win32=error.error)
    except Exception:
        result.update(stage=99, win32=0)
    finally:
        stop.set()
        if watchdog_started:
            watchdog.join(2)
            watchdog_clean = not watchdog.is_alive()
        elif watchdog_handle:
            w.close(watchdog_handle)
        for token in (impersonation, primary):
            if token:
                w.close(token)
        if process.process:
            C.set_last_error(0)
            killed = bool(job and w.job_kill(job, 125))
            result.update(terminate_job_ok=killed, terminate_job_win32=0 if killed else C.get_last_error())
            if w.wait(process.process, 100) != 0:
                C.set_last_error(0)
                killed = bool(w.process_kill(process.process, 125))
                result.update(terminate_process_ok=killed, terminate_process_win32=0 if killed else C.get_last_error())
            exited = w.wait(process.process, 5000) == 0
            if not exited and job:
                w.close(job)
                job = None
                exited = w.wait(process.process, 5000) == 0
            result["owned_termination_confirmed"] = bool(exited and watchdog_clean)
            w.close(process.thread)
            w.close(process.process)
        if job:
            w.close(job)
        if attrs_ready:
            w.attr_delete(attrs_buffer)
        if not result["owned_termination_confirmed"]:
            result["child_comparison_passed"] = False
    result["elapsed_ms"] = min(int((time.monotonic() - started) * 1000), 60000)
    return result


def run(binding_path, expected_binding):
    if sys.platform != "win32" or C.sizeof(C.c_void_p) != 8:
        raise ValueError()
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", expected_binding):
        raise ValueError()
    binding_raw = boot_read(binding_path, 16384)
    if sha(binding_raw) != expected_binding:
        raise ValueError()
    binding = json.loads(binding_raw, object_pairs_hook=unique)
    fields = {"schema", "script_sha256", "v1_dependency_sha256", "setup_receipt_sha256",
              "collector_sha256", "collector_bytes", "collector_appcontainer_sid", "broker_user_sid"}
    if not isinstance(binding, dict) or set(binding) != fields or binding["schema"] != SCHEMA:
        raise ValueError()
    for field in ("script_sha256", "v1_dependency_sha256", "setup_receipt_sha256", "collector_sha256"):
        if not isinstance(binding[field], str) or not re.fullmatch(r"sha256:[0-9a-f]{64}", binding[field]):
            raise ValueError()
    if binding["v1_dependency_sha256"] != DEPENDENCY_ID:
        raise ValueError()
    if type(binding["collector_bytes"]) is not int or not 0 < binding["collector_bytes"] <= 64 * 1024 * 1024:
        raise ValueError()
    for field in ("collector_appcontainer_sid", "broker_user_sid"):
        if not isinstance(binding[field], str) or not re.fullmatch(r"S-1-[0-9-]{1,160}", binding[field]):
            raise ValueError()
    if os.path.abspath(__file__).replace("/", "\\").lower() != SCRIPT.lower():
        raise ValueError()
    script = boot_read(SCRIPT, 131072)
    dependency = boot_read(DEPENDENCY, 131072)
    if sha(script) != binding["script_sha256"] or sha(dependency) != DEPENDENCY_ID:
        raise ValueError()
    v = load_frozen_dependency(dependency)
    w = v.Win()
    add_apis(v, w)
    pins = []
    expected, admin, derived, wrong, descriptor = (v.PTR() for _ in range(5))
    broker = v.HANDLE()
    report = {"schema": "RP02_LPAC_ACCESSCHECK_REPORT_V2", "code": "ACCESSCHECK_REFUSED",
              "children": [], "mechanism_comparison_passed": False,
              "kernel_class46_status_proven": False, "security_result_accepted": False,
              "stage": 0, "win32": 0}
    output_created = False
    try:
        for path, maximum, identity in ((binding_path, 16384, expected_binding),
                                        (SCRIPT, 131072, binding["script_sha256"]),
                                        (DEPENDENCY, 131072, DEPENDENCY_ID),
                                        (v.SETUP, 262144, binding["setup_receipt_sha256"]),
                                        (v.EXE, 64 * 1024 * 1024, binding["collector_sha256"])):
            raw = v.exact_read(w, path, maximum, pins)
            if sha(raw) != identity or (path == v.EXE and len(raw) != binding["collector_bytes"]):
                raise v.Failure(10)
        v.need(w.sid_parse(binding["broker_user_sid"], C.byref(admin)), 20)
        v.need(w.sid_parse(binding["collector_appcontainer_sid"], C.byref(expected)), 21)
        v.need(w.sid_parse(WRONG_SID, C.byref(wrong)), 22)
        if not w.valid_sid(wrong) or w.equal_sid(expected, wrong):
            raise v.Failure(23)
        v.need(w.open_token(w.current(), 8, C.byref(broker)), 24)
        detail, buffer, length = v.query(w, broker, 1)
        if buffer is None:
            raise v.Failure(25)
        pointer = v.PTR.from_address(C.addressof(buffer)).value
        if not v.contained_sid(w, buffer, length, pointer) or not w.equal_sid(pointer, admin):
            raise v.Failure(26)
        if w.derive(v.PROFILE, C.byref(derived)) != 0 or not derived or not w.equal_sid(derived, expected):
            raise v.Failure(27)
        sddl = "D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;" + binding["broker_user_sid"] + ")(A;OICI;RC;;;OW)"
        v.need(w.sd_parse(sddl, 1, C.byref(descriptor), None), 28)
        security = v.SecurityAttributes(C.sizeof(v.SecurityAttributes), descriptor, 0)
        v.need(w.mkdir(OUTPUT, C.byref(security)), 29)
        output_created = True
        for lpac in (True, False):
            result = one_child(v, w, binding, expected, admin, descriptor, lpac)
            report["children"].append(result)
            # No second child if the first owned child was not confirmed gone.
            if not result["owned_termination_confirmed"]:
                break
        passed = (len(report["children"]) == 2
                  and all(child["child_comparison_passed"] for child in report["children"]))
        report.update(mechanism_comparison_passed=passed,
                      code="ACCESSCHECK_COMPARISON_PASS" if passed else "ACCESSCHECK_COMPARISON_FAIL")
    except v.Failure as error:
        report.update(stage=error.stage, win32=error.error)
    except Exception:
        report.update(stage=99, win32=0)
    finally:
        if descriptor:
            w.local_free(descriptor)
        for sid in (expected, admin, wrong):
            if sid:
                w.local_free(sid)
        if derived:
            w.sid_free(derived)
        if broker:
            w.close(broker)
        for pin in pins:
            w.close(pin)
    if not output_created:
        raise ValueError()
    inventory = [v.write_new(OUTPUT + r"\REPORT.json", report)]
    receipt = {"schema": "RP02_LPAC_ACCESSCHECK_RUN_RECEIPT_V2",
               "binding_sha256": expected_binding, "script_sha256": binding["script_sha256"],
               "v1_dependency_sha256": DEPENDENCY_ID, "setup_receipt_sha256": binding["setup_receipt_sha256"],
               "collector_sha256": binding["collector_sha256"], "code": report["code"],
               "child_count": len(report["children"]), "all_children_never_resumed": True,
               "all_owned_termination_confirmed": bool(report["children"] and all(
                   child["owned_termination_confirmed"] for child in report["children"])),
               "mechanism_comparison_passed": report["mechanism_comparison_passed"],
               "kernel_class46_status_proven": False, "security_result_accepted": False}
    inventory.append(v.write_new(OUTPUT + r"\RUN-RECEIPT.json", receipt))
    v.write_new(OUTPUT + r"\FILE-INVENTORY.json",
                {"schema": "RP02_LPAC_ACCESSCHECK_FILE_INVENTORY_V2", "files": inventory,
                 "inventory_excludes_self": True})
    print(report["code"])
    return 0 if report["mechanism_comparison_passed"] else 2


def main():
    try:
        if len(sys.argv) != 3:
            raise ValueError()
        return run(sys.argv[1], sys.argv[2])
    except Exception:
        print("ACCESSCHECK_REFUSED")
        return 2


if __name__ == "__main__":
    sys.exit(main())
