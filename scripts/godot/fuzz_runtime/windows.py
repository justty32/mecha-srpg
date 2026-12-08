"""Owned Windows process containment for fuzz; no game logic."""
import ctypes as c
from ctypes import wintypes as w
import os

k = c.WinDLL("kernel32", use_last_error=True)
HANDLE = w.HANDLE
SIZE = c.c_size_t


class Basic(c.Structure):
    _fields_ = [("PerProcessUserTimeLimit", c.c_longlong), ("PerJobUserTimeLimit", c.c_longlong),
                ("LimitFlags", w.DWORD), ("MinimumWorkingSetSize", SIZE), ("MaximumWorkingSetSize", SIZE),
                ("ActiveProcessLimit", w.DWORD), ("Affinity", SIZE), ("PriorityClass", w.DWORD),
                ("SchedulingClass", w.DWORD)]


class Io(c.Structure):
    _fields_ = [(name, c.c_ulonglong) for name in ("ReadOperationCount", "WriteOperationCount",
                "OtherOperationCount", "ReadTransferCount", "WriteTransferCount", "OtherTransferCount")]


class Extended(c.Structure):
    _fields_ = [("BasicLimitInformation", Basic), ("IoInfo", Io), ("ProcessMemoryLimit", SIZE),
                ("JobMemoryLimit", SIZE), ("PeakProcessMemoryUsed", SIZE), ("PeakJobMemoryUsed", SIZE)]


def signature(name, restype, *args):
    fn = getattr(k, name)
    fn.restype, fn.argtypes = restype, args
    return fn


create = signature("CreateJobObjectW", HANDLE, c.c_void_p, w.LPCWSTR)
set_info = signature("SetInformationJobObject", w.BOOL, HANDLE, c.c_int, c.c_void_p, w.DWORD)
assign = signature("AssignProcessToJobObject", w.BOOL, HANDLE, HANDLE)
terminate = signature("TerminateJobObject", w.BOOL, HANDLE, w.UINT)
close = signature("CloseHandle", w.BOOL, HANDLE)
open_process = signature("OpenProcess", HANDLE, w.DWORD, w.BOOL, w.DWORD)
wait = signature("WaitForSingleObject", w.DWORD, HANDLE, w.DWORD)
affinity = signature("GetProcessAffinityMask", w.BOOL, HANDLE, c.POINTER(SIZE), c.POINTER(SIZE))
set_affinity = signature("SetProcessAffinityMask", w.BOOL, HANDLE, SIZE)
set_priority = signature("SetPriorityClass", w.BOOL, HANDLE, w.DWORD)
current = signature("GetCurrentProcess", HANDLE)


def checked(value):
    if not value:
        raise c.WinError(c.get_last_error())
    return value


class Ownership:
    def __init__(self, parent_pid):
        # Parent identity comes only from the immediate caller, never arbitrary CLI PID.
        if parent_pid != os.getppid():
            raise ValueError("caller PID is not this supervisor's immediate parent")
        self.parent = checked(open_process(0x100000 | 0x200, False, parent_pid))  # SYNCHRONIZE | SET_INFORMATION
        self.job = None
        try:
            self.job = checked(create(None, None))
            allowed, system = SIZE(), SIZE()
            checked(affinity(current(), c.byref(allowed), c.byref(system)))
            bits = [1 << i for i in range(allowed.value.bit_length()) if allowed.value & (1 << i)]
            self.mask = sum(bits[:2])
            info = Extended()
            # KILL_ON_JOB_CLOSE | AFFINITY | PRIORITY_CLASS; inherited by descendants.
            info.BasicLimitInformation.LimitFlags = 0x2000 | 0x10 | 0x20
            info.BasicLimitInformation.Affinity = self.mask
            info.BasicLimitInformation.PriorityClass = 0x4000  # BELOW_NORMAL
            checked(set_info(self.job, 9, c.byref(info), c.sizeof(info)))
            checked(set_affinity(current(), self.mask))
            checked(set_priority(current(), 0x4000))
            checked(set_affinity(self.parent, self.mask))
            checked(set_priority(self.parent, 0x4000))
        except BaseException:
            self.close()
            raise

    def add(self, process):
        checked(assign(self.job, HANDLE(int(process._handle))))

    def parent_gone(self):
        result = wait(self.parent, 0)
        if result == 0xFFFFFFFF:
            raise c.WinError(c.get_last_error())
        return result == 0

    def kill(self):
        checked(terminate(self.job, 124))

    def close(self):
        failure = None
        if self.job:
            if not close(self.job):
                failure = c.WinError(c.get_last_error())
            self.job = None
        if self.parent:
            if not close(self.parent) and failure is None:
                failure = c.WinError(c.get_last_error())
            self.parent = None
        if failure:
            raise failure
