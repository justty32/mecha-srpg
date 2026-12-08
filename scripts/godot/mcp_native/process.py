"""Contain only the developer MCP Godot process launched by this invocation."""
import ctypes
import subprocess


def launch(command, **kwargs):
    process = subprocess.Popen(command, creationflags=subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS, **kwargs)
    try:
        kernel = ctypes.windll.kernel32
        kernel.OpenProcess.restype = ctypes.c_void_p
        handle = kernel.OpenProcess(0x0200 | 0x0400, False, process.pid)
        if not handle: raise RuntimeError("Cannot open own developer MCP process")
        try:
            mask, system = ctypes.c_size_t(), ctypes.c_size_t()
            if not kernel.GetProcessAffinityMask(ctypes.c_void_p(handle), ctypes.byref(mask), ctypes.byref(system)):
                raise RuntimeError("Cannot read developer MCP affinity")
            bits = [1 << i for i in range(64) if mask.value & (1 << i)][:2]
            if not kernel.SetProcessAffinityMask(ctypes.c_void_p(handle), ctypes.c_size_t(sum(bits))):
                raise RuntimeError("Cannot limit developer MCP affinity")
        finally:
            kernel.CloseHandle(ctypes.c_void_p(handle))
    except BaseException:
        stop(process)
        raise
    return process


def stop(process):
    if process.poll() is None:
        subprocess.run(["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       creationflags=subprocess.CREATE_NO_WINDOW, check=False, timeout=10)
    process.wait()
