"""Synthetic never-resumed token diagnostic; authority is the outer Library lease.

Source-only until its exact script/binding identities receive an execution grant.
This diagnostic is never an accepted isolation result and never runs a workload.
"""
import ctypes as C
import hashlib
import json
import os
from pathlib import Path, PureWindowsPath
import re
import sys
import threading
import time

ROOT = r"C:\rp02-synthetic-20261020-v2"
SETUP = r"C:\rp02-setup-evidence-20261020-v2\SETUP-RECEIPT.json"
EXE = ROOT + r"\bin\collector.exe"
CWD = ROOT + r"\work\collector"
OUTPUT = r"C:\rp02-token-diagnostic-20261020-v1"
PROFILE = "Kammi.RP02.Synthetic.20261020.v2.collector"
SCRIPT = (r"C:\code land\clean-rust\program-infrastructure\governance"
          r"\rp02_projection_completion_v1\token_diagnostic_v1.py")
SCHEMA = "RP02_TOKEN_DIAGNOSTIC_BINDING_V1"
CLASSES = (29, 46, 21, 20, 31, 30, 25, 2, 3, 11)
MAX_QUERY = 65536
MAX_IMAGE = 64 * 1024 * 1024
U32 = C.c_uint32
I32 = C.c_int32
U16 = C.c_uint16
U64 = C.c_uint64
I64 = C.c_int64
UPTR = C.c_size_t
PTR = C.c_void_p
HANDLE = PTR
BOOL = I32
PWSTR = C.c_wchar_p
INVALID = C.c_void_p(-1).value


class SecurityAttributes(C.Structure):
    _fields_ = [("length", U32), ("descriptor", PTR), ("inherit", BOOL)]


class SidAttributes(C.Structure):
    _fields_ = [("sid", PTR), ("attributes", U32)]


class Capabilities(C.Structure):
    _fields_ = [("sid", PTR), ("capabilities", PTR), ("count", U32), ("reserved", U32)]


class Startup(C.Structure):
    _fields_ = [("cb", U32), ("reserved", PWSTR), ("desktop", PWSTR),
                ("title", PWSTR), ("x", U32), ("y", U32), ("xsize", U32),
                ("ysize", U32), ("xchars", U32), ("ychars", U32),
                ("fill", U32), ("flags", U32), ("show", U16),
                ("reserved_bytes", U16), ("reserved_ptr", PTR),
                ("stdin", HANDLE), ("stdout", HANDLE), ("stderr", HANDLE)]


class StartupEx(C.Structure):
    _fields_ = [("startup", Startup), ("attributes", PTR)]


class ProcessInfo(C.Structure):
    _fields_ = [("process", HANDLE), ("thread", HANDLE), ("pid", U32), ("tid", U32)]


class BasicLimits(C.Structure):
    _fields_ = [("process_time", I64), ("job_time", I64), ("flags", U32),
                ("working_min", UPTR), ("working_max", UPTR), ("active", U32),
                ("affinity", UPTR), ("priority", U32), ("scheduling", U32)]


class IoCounters(C.Structure):
    _fields_ = [(name, U64) for name in ("read_ops", "write_ops", "other_ops",
                                       "read_bytes", "write_bytes", "other_bytes")]


class ExtendedLimits(C.Structure):
    _fields_ = [("basic", BasicLimits), ("io", IoCounters),
                ("process_memory", UPTR), ("job_memory", UPTR),
                ("peak_process", UPTR), ("peak_job", UPTR)]


class CpuLimits(C.Structure):
    _fields_ = [("flags", U32), ("rate", U32)]


class Luid(C.Structure):
    _fields_ = [("low", U32), ("high", I32)]


class Privilege(C.Structure):
    _fields_ = [("luid", Luid), ("attributes", U32)]


class Groups(C.Structure):
    _fields_ = [("count", U32), ("items", SidAttributes * 1)]


class Privileges(C.Structure):
    _fields_ = [("count", U32), ("items", Privilege * 1)]


class Failure(Exception):
    def __init__(self, stage, error=0):
        self.stage = int(stage)
        self.error = int(error)


def api(dll, name, result, *args):
    function = getattr(dll, name)
    function.restype = result
    function.argtypes = list(args)
    return function


class Win:
    def __init__(self):
        k = C.WinDLL("kernel32.dll", use_last_error=True)
        a = C.WinDLL("advapi32.dll", use_last_error=True)
        u = C.WinDLL("userenv.dll", use_last_error=True)
        self.close = api(k, "CloseHandle", BOOL, HANDLE)
        self.local_free = api(k, "LocalFree", PTR, PTR)
        self.current = api(k, "GetCurrentProcess", HANDLE)
        self.duplicate = api(k, "DuplicateHandle", BOOL, HANDLE, HANDLE,
                             HANDLE, C.POINTER(HANDLE), U32, BOOL, U32)
        self.attrs = api(k, "GetFileAttributesW", U32, PWSTR)
        self.create_file = api(k, "CreateFileW", HANDLE, PWSTR, U32, U32,
                               PTR, U32, U32, HANDLE)
        self.final_path = api(k, "GetFinalPathNameByHandleW", U32, HANDLE,
                              PWSTR, U32, U32)
        self.info = api(k, "GetFileInformationByHandleEx", BOOL, HANDLE,
                        I32, PTR, U32)
        self.size = api(k, "GetFileSizeEx", BOOL, HANDLE, C.POINTER(I64))
        self.read = api(k, "ReadFile", BOOL, HANDLE, PTR, U32,
                        C.POINTER(U32), PTR)
        self.mkdir = api(k, "CreateDirectoryW", BOOL, PWSTR,
                         C.POINTER(SecurityAttributes))
        self.open_token = api(a, "OpenProcessToken", BOOL, HANDLE, U32,
                              C.POINTER(HANDLE))
        self.query = api(a, "GetTokenInformation", BOOL, HANDLE, I32, PTR,
                         U32, C.POINTER(U32))
        self.valid_sid = api(a, "IsValidSid", BOOL, PTR)
        self.sid_length = api(a, "GetLengthSid", U32, PTR)
        self.equal_sid = api(a, "EqualSid", BOOL, PTR, PTR)
        self.sid_parse = api(a, "ConvertStringSidToSidW", BOOL, PWSTR,
                             C.POINTER(PTR))
        self.sid_free = api(a, "FreeSid", PTR, PTR)
        self.derive = api(u, "DeriveAppContainerSidFromAppContainerName", I32,
                          PWSTR, C.POINTER(PTR))
        self.sd_parse = api(a, "ConvertStringSecurityDescriptorToSecurityDescriptorW",
                            BOOL, PWSTR, U32, C.POINTER(PTR), C.POINTER(U32))
        self.attr_init = api(k, "InitializeProcThreadAttributeList", BOOL, PTR,
                             U32, U32, C.POINTER(UPTR))
        self.attr_set = api(k, "UpdateProcThreadAttribute", BOOL, PTR, U32,
                            UPTR, PTR, UPTR, PTR, PTR)
        self.attr_delete = api(k, "DeleteProcThreadAttributeList", None, PTR)
        self.job_create = api(k, "CreateJobObjectW", HANDLE, PTR, PWSTR)
        self.job_set = api(k, "SetInformationJobObject", BOOL, HANDLE,
                           I32, PTR, U32)
        self.assign = api(k, "AssignProcessToJobObject", BOOL, HANDLE, HANDLE)
        self.job_kill = api(k, "TerminateJobObject", BOOL, HANDLE, U32)
        self.process_kill = api(k, "TerminateProcess", BOOL, HANDLE, U32)
        self.wait = api(k, "WaitForSingleObject", U32, HANDLE, U32)
        self.create_process = api(k, "CreateProcessW", BOOL, PWSTR, PWSTR,
                                  C.POINTER(SecurityAttributes),
                                  C.POINTER(SecurityAttributes), BOOL, U32,
                                  PTR, PWSTR, C.POINTER(Startup),
                                  C.POINTER(ProcessInfo))
        self.windows = api(k, "GetWindowsDirectoryW", U32, PWSTR, U32)


def need(value, stage):
    if not value:
        raise Failure(stage, C.get_last_error())
    return value


def digest(raw):
    return "sha256:" + hashlib.sha256(raw).hexdigest()


def canonical(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=True,
                      separators=(",", ":"), allow_nan=False).encode("ascii")


def unique_object(pairs):
    value = {}
    for key, item in pairs:
        if key in value:
            raise Failure(10)
        value[key] = item
    return value


def clean_local(text):
    if not isinstance(text, str) or "\0" in text:
        raise Failure(11)
    path = PureWindowsPath(text)
    if not re.fullmatch(r"[A-Za-z]:", path.drive) or not path.is_absolute():
        raise Failure(11)
    if any(part in (".", "..") for part in re.split(r"[\\/]", text)):
        raise Failure(11)
    return text.replace("/", "\\")


def exact_read(w, path, maximum, retained=None):
    path = clean_local(path)
    # All ancestor checks precede opening; actual-handle checks follow opening.
    for item in (PureWindowsPath(path), *PureWindowsPath(path).parents):
        flags = w.attrs(str(item))
        if flags == 0xFFFFFFFF or flags & 0x400:
            raise Failure(12)
    h = w.create_file(path, 0x80000000, 1, None, 3, 0x00200000, None)
    need(h and h != INVALID, 13)
    try:
        tag = (U32 * 2)()
        need(w.info(h, 9, tag, C.sizeof(tag)), 14)
        if tag[0] & (0x400 | 0x10):
            raise Failure(14)
        name = C.create_unicode_buffer(32768)
        n = w.final_path(h, name, len(name), 0)
        if not 0 < n < len(name) or name.value.lower() != ("\\\\?\\" + path).lower():
            raise Failure(15)
        length = I64()
        need(w.size(h, C.byref(length)), 16)
        if not 0 <= length.value <= maximum:
            raise Failure(16)
        chunks = []
        remaining = length.value
        buffer = C.create_string_buffer(65536)
        while remaining:
            count = U32()
            need(w.read(h, buffer, min(65536, remaining), C.byref(count), None), 17)
            if not 0 < count.value <= remaining:
                raise Failure(17)
            chunks.append(buffer.raw[:count.value])
            remaining -= count.value
        raw = b"".join(chunks)
        if retained is not None:
            retained.append(h)
            h = None
        return raw
    finally:
        if h:
            w.close(h)


def query(w, token, class_id):
    detail = {"class_id": class_id, "sizing_ok": False, "sizing_win32": 0,
              "needed": 0, "read_attempted": False, "read_ok": False,
              "read_win32": 0, "returned": 0, "minimum_size_ok": False}
    length = U32()
    C.set_last_error(0)
    ok = w.query(token, class_id, None, 0, C.byref(length))
    detail.update(sizing_ok=bool(ok), sizing_win32=0 if ok else C.get_last_error(),
                  needed=length.value)
    if not 0 < length.value <= MAX_QUERY:
        return detail, None, 0
    capacity = length.value
    buffer = (U64 * ((capacity + 7) // 8))()
    returned = U32()
    C.set_last_error(0)
    ok = w.query(token, class_id, buffer, capacity, C.byref(returned))
    detail.update(read_attempted=True, read_ok=bool(ok),
                  read_win32=0 if ok else C.get_last_error(), returned=returned.value)
    if class_id in (1, 25):  # TOKEN_USER / TOKEN_MANDATORY_LABEL
        minimum = C.sizeof(SidAttributes)
    elif class_id == 31:  # TOKEN_APPCONTAINER_INFORMATION
        minimum = C.sizeof(PTR)
    else:
        minimum = 4
    detail["minimum_size_ok"] = bool(ok and minimum <= returned.value <= capacity)
    if not detail["minimum_size_ok"]:
        return detail, None, 0
    return detail, buffer, returned.value


def contained_sid(w, buffer, length, pointer):
    base = C.addressof(buffer)
    if not pointer or not base <= pointer <= base + length - 8:
        return False
    # SID header count is read only after its header is within returned bytes.
    count = C.c_ubyte.from_address(pointer + 1).value
    if count > 15 or pointer + 8 + 4 * count > base + length:
        return False
    return bool(w.valid_sid(pointer) and w.sid_length(pointer) == 8 + 4 * count)


def query_facts(w, token, expected_sid):
    facts, details = {}, []
    layouts = {}
    for class_id in CLASSES:
        detail, buffer, length = query(w, token, class_id)
        details.append(detail)
        if buffer is None:
            layouts[class_id] = False
            continue
        address = C.addressof(buffer)
        scalar = U32.from_address(address).value
        if class_id in (29, 46, 21, 20):
            detail["scalar_u32"] = scalar
            detail["exact_u32_size"] = length == 4
            layouts[class_id] = length == 4
            facts[str(class_id)] = scalar
        elif class_id in (31, 25):
            pointer = PTR.from_address(address).value
            valid = contained_sid(w, buffer, length, pointer)
            detail["sid_valid"] = valid
            layouts[class_id] = valid
            if class_id == 31:
                detail["expected_sid_match"] = bool(valid and w.equal_sid(pointer, expected_sid))
                facts["package_matches"] = detail["expected_sid_match"]
            elif valid:
                count = C.c_ubyte.from_address(pointer + 1).value
                detail["integrity_subauthority_count"] = count
                if count:
                    rid = U32.from_address(pointer + 8 + 4 * (count - 1)).value
                    detail["integrity_rid"] = rid
                    facts["integrity_rid"] = rid
        else:
            offset = Privileges.items.offset if class_id == 3 else Groups.items.offset
            item_size = C.sizeof(Privilege) if class_id == 3 else C.sizeof(SidAttributes)
            maximum = 128 if class_id == 3 else 256
            layout_ok = scalar <= maximum and (scalar == 0 or offset + scalar * item_size <= length)
            if layout_ok and class_id != 3:
                # Groups, capabilities and restricting SIDs share this layout.
                # No SID text or contents leave the numeric diagnostic.
                for i in range(scalar):
                    item = SidAttributes.from_address(address + offset + i * item_size)
                    if not contained_sid(w, buffer, length, item.sid):
                        layout_ok = False
                        break
            detail.update(count=scalar, array_layout_valid=layout_ok)
            layouts[class_id] = layout_ok
            if layout_ok:
                facts[str(class_id)] = scalar
                if class_id == 3:
                    enabled = 0
                    for i in range(scalar):
                        item = Privilege.from_address(address + offset + i * item_size)
                        enabled += bool(item.attributes & 2)
                    detail["enabled_privilege_count"] = enabled
    control = {"class_id": 46, "fixed_u32_control": True}
    value, length = U32(), U32()
    C.set_last_error(0)
    ok = w.query(token, 46, C.byref(value), 4, C.byref(length))
    control.update(read_ok=bool(ok), read_win32=0 if ok else C.get_last_error(),
                   returned=length.value)
    if ok and length.value == 4:
        control["scalar_u32"] = value.value
    # Mirror the current frozen validator's exact predicate values. This
    # diagnostic does not silently change ==1 into a nonzero acceptance gate.
    valid = (facts.get("29") == 1 and facts.get("46") == 1
             and facts.get("21") == 1 and facts.get("20") == 0
             and facts.get("package_matches") is True and facts.get("30") == 0
             and 0 <= facts.get("integrity_rid", 0xFFFFFFFF) <= 4096)
    required_layouts = all(layouts.get(class_id, False)
                           for class_id in (29, 46, 21, 20, 31, 30, 25, 2, 3))
    return details, control, valid, required_layouts


def write_new(path, value):
    data = canonical(value)
    with open(path, "xb") as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())
    return {"name": Path(path).name, "sha256": digest(data), "bytes": len(data)}


def run(binding_path, expected_binding):
    if sys.platform != "win32" or C.sizeof(PTR) != 8:
        raise Failure(1)
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", expected_binding):
        raise Failure(2)
    w = Win()
    binding_raw = exact_read(w, binding_path, 16384)
    if digest(binding_raw) != expected_binding:
        raise Failure(3)
    binding = json.loads(binding_raw, object_pairs_hook=unique_object)
    fields = {"schema", "script_sha256", "setup_receipt_sha256", "collector_sha256",
              "collector_bytes", "collector_appcontainer_sid", "broker_user_sid"}
    if not isinstance(binding, dict) or set(binding) != fields or binding["schema"] != SCHEMA:
        raise Failure(4)
    for field in ("script_sha256", "setup_receipt_sha256", "collector_sha256"):
        if not isinstance(binding[field], str) or not re.fullmatch(r"sha256:[0-9a-f]{64}", binding[field]):
            raise Failure(5)
    if type(binding["collector_bytes"]) is not int or not 0 < binding["collector_bytes"] <= MAX_IMAGE:
        raise Failure(5)
    for field in ("collector_appcontainer_sid", "broker_user_sid"):
        if not isinstance(binding[field], str) or not re.fullmatch(r"S-1-[0-9-]{1,160}", binding[field]):
            raise Failure(5)
    if clean_local(os.path.abspath(__file__)).lower() != SCRIPT.lower():
        raise Failure(6)
    if digest(exact_read(w, SCRIPT, 131072)) != binding["script_sha256"]:
        raise Failure(6)
    if digest(exact_read(w, SETUP, 262144)) != binding["setup_receipt_sha256"]:
        raise Failure(7)
    image = exact_read(w, EXE, MAX_IMAGE)
    if len(image) != binding["collector_bytes"] or digest(image) != binding["collector_sha256"]:
        raise Failure(8)
    del image
    # Every subsequently reported path/source/key is from fixed vocabulary only.
    expected_sid, admin_sid, derived, descriptor = PTR(), PTR(), PTR(), PTR()
    broker_token, child_token, job = HANDLE(), HANDLE(), None
    process = ProcessInfo()
    attrs_ready = False
    attrs_buffer = None
    stop = threading.Event()
    watchdog = None
    watchdog_started = False
    watchdog_handle = HANDLE()
    image_pins = []
    output_created = False
    report = {"schema": "RP02_TOKEN_DIAGNOSTIC_REPORT_V1", "code": "DIAGNOSTIC_REFUSED",
              "stage": 0, "win32": 0, "queries": [], "fixed_u32_control": {},
              "child_created": False, "child_never_resumed": True,
              "owned_termination_confirmed": False, "frozen_scalar_predicates_passed": False,
              "required_query_layouts_passed": False,
              "security_result_accepted": False}
    started = time.monotonic()
    try:
        # Pin this exact byte identity against write/delete throughout launch
        # and inspection. No file bytes are accepted solely from a preflight.
        image = exact_read(w, EXE, MAX_IMAGE, image_pins)
        if len(image) != binding["collector_bytes"] or digest(image) != binding["collector_sha256"]:
            raise Failure(8)
        del image
        need(w.sid_parse(binding["broker_user_sid"], C.byref(admin_sid)), 20)
        need(w.sid_parse(binding["collector_appcontainer_sid"], C.byref(expected_sid)), 21)
        need(w.open_token(w.current(), 8, C.byref(broker_token)), 22)
        detail, buffer, length = query(w, broker_token, 1)
        # TokenUser uses the same SID_AND_ATTRIBUTES leading pointer layout.
        if buffer is None:
            raise Failure(22, detail["read_win32"] or detail["sizing_win32"])
        pointer = PTR.from_address(C.addressof(buffer)).value
        if not contained_sid(w, buffer, length, pointer) or not w.equal_sid(pointer, admin_sid):
            raise Failure(23)
        if w.derive(PROFILE, C.byref(derived)) != 0 or not derived or not w.equal_sid(derived, expected_sid):
            raise Failure(24)
        sddl = ("D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;" + binding["broker_user_sid"]
                + ")(A;OICI;RC;;;OW)")
        need(w.sd_parse(sddl, 1, C.byref(descriptor), None), 25)
        security = SecurityAttributes(C.sizeof(SecurityAttributes), descriptor, 0)
        need(w.mkdir(OUTPUT, C.byref(security)), 26)  # existing evidence always refuses
        output_created = True
        job = need(w.job_create(None, None), 27)
        limits = ExtendedLimits()
        limits.basic.flags = 0x2000 | 8 | 0x100 | 0x200 | 2 | 0x400
        limits.basic.active = 1
        limits.basic.process_time = 5 * 10_000_000
        limits.process_memory = limits.job_memory = 128 * 1024 * 1024
        need(w.job_set(job, 9, C.byref(limits), C.sizeof(limits)), 28)
        cpu = CpuLimits(1 | 4, 2000)
        need(w.job_set(job, 15, C.byref(cpu), C.sizeof(cpu)), 29)
        ui = U32(511)
        need(w.job_set(job, 4, C.byref(ui), C.sizeof(ui)), 30)
        attr_size = UPTR()
        C.set_last_error(0)
        first = w.attr_init(None, 3, 0, C.byref(attr_size))
        if first or C.get_last_error() != 122 or not 0 < attr_size.value <= MAX_QUERY:
            raise Failure(31)
        attrs_buffer = (U64 * ((attr_size.value + 7) // 8))()
        need(w.attr_init(attrs_buffer, 3, 0, C.byref(attr_size)), 32)
        attrs_ready = True
        capabilities = Capabilities(derived, None, 0, 0)
        optout, child_policy = U32(1), U32(1)
        for key, value in ((0x20009, capabilities), (0x2000F, optout), (0x2000E, child_policy)):
            need(w.attr_set(attrs_buffer, 0, key, C.byref(value), C.sizeof(value), None, None), 33)
        startup = StartupEx()
        startup.startup.cb = C.sizeof(StartupEx)
        startup.attributes = C.cast(attrs_buffer, PTR)
        windows = C.create_unicode_buffer(32768)
        n = w.windows(windows, len(windows))
        if not 0 < n < len(windows):
            raise Failure(34)
        env = C.create_unicode_buffer("LOCALAPPDATA=" + CWD + "\0SystemRoot="
                                      + windows.value + "\0TEMP=" + CWD + "\0TMP="
                                      + CWD + "\0WINDIR=" + windows.value + "\0\0")
        command = C.create_unicode_buffer('"' + EXE + '"')
        # No arguments, handles, debug flag, shell, loader probes or ResumeThread.
        flags = 0x00080000 | 4 | 0x400 | 0x08000000
        need(w.create_process(EXE, command, C.byref(security), C.byref(security),
                              0, flags, env, CWD, C.byref(startup.startup), C.byref(process)), 35)
        report["child_created"] = True
        need(w.assign(job, process.process), 36)
        need(w.duplicate(w.current(), job, w.current(), C.byref(watchdog_handle),
                         0, 0, 2), 38)

        def wall_bound():
            try:
                if not stop.wait(15):
                    w.job_kill(watchdog_handle, 125)  # independent owned handle
            except Exception:
                pass  # no native traceback or OS error text is emitted
            finally:
                w.close(watchdog_handle)

        watchdog = threading.Thread(target=wall_bound, daemon=True)
        watchdog.start()
        watchdog_started = True
        C.set_last_error(0)
        ok = w.open_token(process.process, 8, C.byref(child_token))
        report["open_token_ok"] = bool(ok)
        report["open_token_win32"] = 0 if ok else C.get_last_error()
        if ok:
            details, control, valid, layouts_valid = query_facts(w, child_token, expected_sid)
            report.update(queries=details, fixed_u32_control=control,
                          frozen_scalar_predicates_passed=valid,
                          required_query_layouts_passed=layouts_valid,
                          code="DIAGNOSTIC_COMPLETE")
        else:
            report.update(stage=37, win32=report["open_token_win32"])
    except Failure as error:
        report.update(stage=error.stage, win32=error.error)
    except Exception:
        report.update(stage=99, win32=0)
    finally:
        stop.set()
        if watchdog_started:
            watchdog.join(2)
            if watchdog.is_alive():
                report.update(code="DIAGNOSTIC_CLEANUP_UNCONFIRMED", frozen_scalar_predicates_passed=False,
                              required_query_layouts_passed=False)
        elif watchdog_handle:
            w.close(watchdog_handle)
        if child_token:
            w.close(child_token)
        if process.process:
            C.set_last_error(0)
            killed = bool(job and w.job_kill(job, 125))
            report["terminate_job_ok"] = killed
            report["terminate_job_win32"] = 0 if killed else C.get_last_error()
            # An empty/unassigned job can terminate successfully without
            # terminating this child, so check the owned process too.
            if w.wait(process.process, 100) != 0:
                C.set_last_error(0)
                killed = bool(w.process_kill(process.process, 125))
                report["terminate_process_ok"] = killed
                report["terminate_process_win32"] = 0 if killed else C.get_last_error()
            exited = w.wait(process.process, 5000) == 0
            if not exited and job:
                w.close(job)  # kill-on-close applies to this exact owned job
                job = None
                exited = w.wait(process.process, 5000) == 0
            report["owned_termination_confirmed"] = exited
            if not exited:
                report.update(code="DIAGNOSTIC_CLEANUP_UNCONFIRMED", frozen_scalar_predicates_passed=False,
                              required_query_layouts_passed=False)
            w.close(process.thread)
            w.close(process.process)
        if job:
            w.close(job)
        if attrs_ready:
            w.attr_delete(attrs_buffer)
        if descriptor:
            w.local_free(descriptor)
        if expected_sid:
            w.local_free(expected_sid)
        if admin_sid:
            w.local_free(admin_sid)
        if derived:
            w.sid_free(derived)
        if broker_token:
            w.close(broker_token)
        for image_pin in image_pins:
            w.close(image_pin)
    if not output_created:
        raise Failure(report["stage"] or 98, report["win32"])
    report["elapsed_ms"] = min(int((time.monotonic() - started) * 1000), 60000)
    inventory = [write_new(OUTPUT + r"\REPORT.json", report)]
    receipt = {"schema": "RP02_TOKEN_DIAGNOSTIC_RUN_RECEIPT_V1",
               "binding_sha256": expected_binding, "script_sha256": binding["script_sha256"],
               "setup_receipt_sha256": binding["setup_receipt_sha256"],
               "collector_sha256": binding["collector_sha256"],
               "code": report["code"], "child_never_resumed": True,
               "owned_termination_confirmed": report["owned_termination_confirmed"],
               "security_result_accepted": False}
    inventory.append(write_new(OUTPUT + r"\RUN-RECEIPT.json", receipt))
    write_new(OUTPUT + r"\FILE-INVENTORY.json",
              {"schema": "RP02_TOKEN_DIAGNOSTIC_FILE_INVENTORY_V1", "files": inventory,
               "inventory_excludes_self": True})
    print(report["code"])
    return 0 if report["code"] == "DIAGNOSTIC_COMPLETE" and report["owned_termination_confirmed"] else 2


def main():
    try:
        if len(sys.argv) != 3:
            raise Failure(2)
        return run(sys.argv[1], sys.argv[2])
    except Exception:
        print("DIAGNOSTIC_REFUSED")
        return 2


if __name__ == "__main__":
    sys.exit(main())
