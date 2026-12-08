"""Bound and reap only process objects reported by our owned Chrome CDP endpoint."""
import ctypes
from ctypes import wintypes
import os


class OwnedProcesses:
    def __init__(self):
        self.handles = {}
        if os.name != 'nt':
            return
        self.api = ctypes.WinDLL('kernel32', use_last_error=True)
        self.api.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
        self.api.OpenProcess.restype = wintypes.HANDLE
        self.api.CloseHandle.argtypes = [wintypes.HANDLE]
        self.api.GetProcessAffinityMask.argtypes = [wintypes.HANDLE,
                                                   ctypes.POINTER(ctypes.c_size_t), ctypes.POINTER(ctypes.c_size_t)]
        self.api.SetProcessAffinityMask.argtypes = [wintypes.HANDLE, ctypes.c_size_t]
        self.api.SetPriorityClass.argtypes = [wintypes.HANDLE, wintypes.DWORD]
        self.api.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
        self.api.WaitForSingleObject.restype = wintypes.DWORD
        self.api.TerminateProcess.argtypes = [wintypes.HANDLE, wintypes.UINT]

    def remember(self, processes):
        if os.name != 'nt':
            return
        for item in processes:
            pid = int(item['id'])
            if pid in self.handles:
                continue
            # Retain exact process handles so PID reuse cannot target unrelated programs.
            handle = self.api.OpenProcess(0x100000 | 0x1000 | 0x0400 | 0x0200 | 0x0001, False, pid)
            if not handle:
                if ctypes.get_last_error() == 87:  # Already exited.
                    continue
                raise ctypes.WinError(ctypes.get_last_error())
            self.handles[pid] = handle
            if not self.api.SetPriorityClass(handle, 0x4000):  # BELOW_NORMAL_PRIORITY_CLASS.
                raise ctypes.WinError(ctypes.get_last_error())
            current, system = ctypes.c_size_t(), ctypes.c_size_t()
            if not self.api.GetProcessAffinityMask(handle, ctypes.byref(current), ctypes.byref(system)):
                raise ctypes.WinError(ctypes.get_last_error())
            available = current.value
            affinity = available & -available
            remaining = available ^ affinity
            if remaining:
                affinity |= remaining & -remaining
            if not affinity or not self.api.SetProcessAffinityMask(handle, affinity):
                raise ctypes.WinError(ctypes.get_last_error())

    def finish(self):
        results = []
        for pid, handle in self.handles.items():
            forced = False
            try:
                state = self.api.WaitForSingleObject(handle, 1000)
                if state == 258:  # WAIT_TIMEOUT, exact owned process still alive.
                    forced = True
                    self.api.TerminateProcess(handle, 1)
                    state = self.api.WaitForSingleObject(handle, 1000)
                results.append(dict(pid=pid, exited=state == 0, forced=forced))
            finally:
                self.api.CloseHandle(handle)
        self.handles.clear()
        return results
