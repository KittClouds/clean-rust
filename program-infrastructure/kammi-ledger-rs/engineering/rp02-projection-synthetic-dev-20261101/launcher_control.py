"""Compare plain Windows creation flags on a harmless synthetic child."""
import ctypes as ct
from ctypes import wintypes as wt
from pathlib import Path
import sys

class Startup(ct.Structure):
    _fields_ = [("cb", wt.DWORD), ("reserved", wt.LPWSTR), ("desktop", wt.LPWSTR),
                ("title", wt.LPWSTR), ("x", wt.DWORD), ("y", wt.DWORD),
                ("xsize", wt.DWORD), ("ysize", wt.DWORD), ("xchars", wt.DWORD),
                ("ychars", wt.DWORD), ("fill", wt.DWORD), ("flags", wt.DWORD),
                ("show", wt.WORD), ("reserved2len", wt.WORD), ("reserved2", ct.POINTER(ct.c_byte)),
                ("stdin", wt.HANDLE), ("stdout", wt.HANDLE), ("stderr", wt.HANDLE)]

class Info(ct.Structure):
    _fields_ = [("process", wt.HANDLE), ("thread", wt.HANDLE), ("pid", wt.DWORD), ("tid", wt.DWORD)]

class StartupEx(ct.Structure):
    _fields_ = [("startup", Startup), ("attributes", wt.LPVOID)]

k = ct.WinDLL("kernel32", use_last_error=True)
k.CreateProcessW.argtypes = [wt.LPCWSTR, wt.LPWSTR, wt.LPVOID, wt.LPVOID, wt.BOOL,
                             wt.DWORD, wt.LPVOID, wt.LPCWSTR, ct.POINTER(Startup), ct.POINTER(Info)]
k.CreateProcessW.restype = wt.BOOL
k.ResumeThread.argtypes = [wt.HANDLE]
k.ResumeThread.restype = wt.DWORD
k.WaitForSingleObject.argtypes = [wt.HANDLE, wt.DWORD]
k.GetExitCodeProcess.argtypes = [wt.HANDLE, ct.POINTER(wt.DWORD)]
k.CloseHandle.argtypes = [wt.HANDLE]
k.InitializeProcThreadAttributeList.argtypes = [wt.LPVOID, wt.DWORD, wt.DWORD, ct.POINTER(ct.c_size_t)]
k.InitializeProcThreadAttributeList.restype = wt.BOOL
k.UpdateProcThreadAttribute.argtypes = [wt.LPVOID, wt.DWORD, ct.c_size_t, wt.LPVOID,
                                        ct.c_size_t, wt.LPVOID, wt.LPVOID]
k.UpdateProcThreadAttribute.restype = wt.BOOL
k.DeleteProcThreadAttributeList.argtypes = [wt.LPVOID]

exe = r"C:\rp02-synthetic-dev-20261101-v11\bin\collector.exe"
cwd = r"C:\rp02-synthetic-dev-20261101-v11\work\collector"
assert Path(exe).exists() and Path(cwd).exists()
env = ct.create_unicode_buffer(f"LOCALAPPDATA={cwd}\0SystemRoot=C:\\Windows\0TEMP={cwd}\0TMP={cwd}\0WINDIR=C:\\Windows\0\0")
for name, flags, environment in (("inherited", 0, None), ("minimal-env", 0x400, env),
                                 ("no-window", 0x08000400, env),
                                 ("suspended-no-window", 0x08000404, env)):
    start, info = Startup(), Info()
    start.cb = ct.sizeof(start)
    command = ct.create_unicode_buffer('"' + exe + '"')
    ok = k.CreateProcessW(exe, command, None, None, False, flags,
                          ct.cast(environment, wt.LPVOID) if environment else None,
                          cwd, ct.byref(start), ct.byref(info))
    if not ok:
        print(name, "create-error", ct.get_last_error())
        continue
    if flags & 4:
        k.ResumeThread(info.thread)
    wait = k.WaitForSingleObject(info.process, 10_000)
    code = wt.DWORD()
    k.GetExitCodeProcess(info.process, ct.byref(code))
    print(name, f"wait={wait:#x}", f"exit={code.value:#010x}")
    k.CloseHandle(info.thread)
    k.CloseHandle(info.process)

size = ct.c_size_t()
k.InitializeProcThreadAttributeList(None, 1, 0, ct.byref(size))
storage = ct.create_string_buffer(size.value)
attributes = ct.cast(storage, wt.LPVOID)
assert k.InitializeProcThreadAttributeList(attributes, 1, 0, ct.byref(size))
policy = wt.DWORD(int(sys.argv[1]) if len(sys.argv) > 1 else 1)
assert k.UpdateProcThreadAttribute(attributes, 0, 0x0002000E,
                                   ct.byref(policy), ct.sizeof(policy), None, None)
extended, info = StartupEx(), Info()
extended.startup.cb = ct.sizeof(extended)
extended.attributes = attributes
command = ct.create_unicode_buffer('"' + exe + '"')
ok = k.CreateProcessW(exe, command, None, None, False, 0x08080404,
                      ct.cast(env, wt.LPVOID), cwd, ct.cast(ct.byref(extended), ct.POINTER(Startup)),
                      ct.byref(info))
if not ok:
    print("extended-child-policy", "create-error", ct.get_last_error())
else:
    k.ResumeThread(info.thread)
    wait = k.WaitForSingleObject(info.process, 10_000)
    code = wt.DWORD()
    k.GetExitCodeProcess(info.process, ct.byref(code))
    print("extended-child-policy", f"policy={policy.value}", f"wait={wait:#x}", f"exit={code.value:#010x}")
    k.CloseHandle(info.thread)
    k.CloseHandle(info.process)
k.DeleteProcThreadAttributeList(attributes)
