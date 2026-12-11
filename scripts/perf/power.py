# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
"""CPU time and idle wakeups of one simulator's Field and WebKit processes.

    power.py sample <udid> <out.tsv>    every second until killed
    power.py report <out.tsv> <log>     the minute between the tour's lines

A simulator's apps are Mac processes, children of that device's launchd_sim,
so `ps` and proc_pid_rusage read them directly. Wakeups are the kernel's
idle and interrupt wakeups: how often a process woke the CPU, the thing that
keeps a phone's CPU out of its low power states.
"""
import ctypes
import re
import subprocess
import sys
import time


def launchd_sim(udid):
    out = subprocess.run(["ps", "-ax", "-o", "pid=,command="], capture_output=True, text=True).stdout
    for line in out.splitlines():
        pid, _, command = line.strip().partition(" ")
        if "launchd_sim" in command and udid in command:
            return pid
    sys.exit(f"No launchd_sim for {udid}: is the simulator booted?")


def seconds(cputime):
    # ps prints [[dd-]hh:]mm:ss.cc
    days, _, rest = cputime.rpartition("-")
    parts = [float(p) for p in rest.split(":")]
    total = 0.0
    for p in parts:
        total = total * 60 + p
    return total + (int(days) * 86400 if days else 0)


class RusageInfoV2(ctypes.Structure):
    _fields_ = [("uuid", ctypes.c_uint8 * 16)] + [(name, ctypes.c_uint64) for name in (
        "user_time", "system_time", "pkg_idle_wkups", "interrupt_wkups", "pageins", "wired_size",
        "resident_size", "phys_footprint", "proc_start_abstime", "proc_exit_abstime",
        "child_user_time", "child_system_time", "child_pkg_idle_wkups", "child_interrupt_wkups",
        "child_pageins", "child_elapsed_abstime", "diskio_bytesread", "diskio_byteswritten")]


libc = ctypes.CDLL("/usr/lib/libSystem.dylib")


def rusage(pid):
    """Package idle wakeups so far, and the memory footprint now (bytes)."""
    info = RusageInfoV2()
    if libc.proc_pid_rusage(pid, 2, ctypes.byref(info)) != 0:
        return None
    return info.pkg_idle_wkups + info.interrupt_wkups, info.phys_footprint


def sample(udid, out):
    parent = launchd_sim(udid)
    with open(out, "w") as f:
        while True:
            now = time.time()
            ps = subprocess.run(["ps", "-ax", "-o", "pid=,ppid=,time=,comm="], capture_output=True, text=True).stdout
            rows = {}
            for line in ps.splitlines():
                bits = line.split(None, 3)
                if len(bits) == 4 and bits[1] == parent and ("WebKit" in bits[3] or bits[3].endswith("/Field")):
                    rows[bits[0]] = (bits[3].rsplit("/", 1)[-1], seconds(bits[2]))
            usage = {pid: rusage(int(pid)) for pid in rows}
            for pid, (name, cpu) in rows.items():
                wakes, footprint = usage[pid] or (-1, -1)
                f.write(f"{now:.2f}\t{pid}\t{name}\t{cpu:.2f}\t{wakes}\t{footprint}\n")
            f.flush()
            time.sleep(max(0, 1 - (time.time() - now)))


def report(tsv, log):
    text = open(log).read()
    begin = float(re.search(r"power\.idle begin ([\d.]+)", text).group(1))
    end = float(re.search(r"power\.idle end ([\d.]+)", text).group(1))
    rows = [line.rstrip("\n").split("\t") for line in open(tsv)]
    rows = [(float(t), pid, name, float(cpu), int(w), int(m)) for t, pid, name, cpu, w, m in rows]
    times = sorted({r[0] for r in rows})

    def at(when):
        # The sample nearest `when`.
        t = min(times, key=lambda x: abs(x - when))
        return t, {r[1]: r for r in rows if r[0] == t}

    def window(title, start, stop):
        t0, first = at(start)
        t1, last = at(stop)
        cpu = {"Field": 0.0, "WebContent": 0.0, "other WebKit": 0.0}
        wakes = dict.fromkeys(cpu, 0)
        # Each process's last sample in the window, against where it stood
        # at the start (or nothing, if it started later): a page put to
        # sleep mid-window still counts until it went.
        inside = [r for r in rows if t0 <= r[0] <= t1]
        for pid in {r[1] for r in inside}:
            r = max((x for x in inside if x[1] == pid), key=lambda x: x[0])
            before = first.get(pid)
            kind = "Field" if r[2] == "Field" else "WebContent" if "WebContent" in r[2] else "other WebKit"
            cpu[kind] += r[3] - (before[3] if before else 0)
            if r[4] >= 0:
                wakes[kind] += r[4] - (before[4] if before and before[4] >= 0 else 0)
        content = sum("WebContent" in r[2] for r in last.values())
        memory = sum(r[5] for r in last.values() if "WebContent" in r[2] and r[5] > 0) / 2**20
        print(f"{title} ({t1 - t0:.0f} s)")
        print(f"  web content processes at the end\t{content}, {memory:.0f} MB footprint")
        for kind in cpu:
            print(f"  {kind}\tCPU {cpu[kind]:.2f} s\twakeups {wakes[kind]}")
        print(f"  all\tCPU {sum(cpu.values()):.2f} s\twakeups {sum(wakes.values())}")

    window("whole idle", begin, end)
    window("first minute", begin, begin + 60)
    window("after the first minute", begin + 60, end)


if __name__ == "__main__":
    if sys.argv[1] == "sample":
        sample(sys.argv[2], sys.argv[3])
    else:
        report(sys.argv[2], sys.argv[3])
