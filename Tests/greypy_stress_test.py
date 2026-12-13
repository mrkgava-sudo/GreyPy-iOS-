#!/usr/bin/env python3
"""Bounded, dependency-free stress suite for GreyPy's CPython runtime.

Run inside GreyPy or with: python3 Tests/greypy_stress_test.py
The default profile is designed for a phone and uses bounded CPU, memory and disk.
"""
import gc
import hashlib
import json
import os
import sys
import tempfile
import time
from pathlib import Path

START = time.perf_counter()
RESULTS = []

def phase(name, fn):
    started = time.perf_counter()
    detail = fn()
    elapsed = time.perf_counter() - started
    RESULTS.append((name, elapsed, detail))
    print("[PASS] {} — {:.2f}s — {}".format(name, elapsed, detail), flush=True)

def cpu_test():
    value = 0
    for i in range(1, 1_200_001):
        value = (value + (i * 31) % 9973) % 1_000_003
    assert value == 113981, "CPU checksum mismatch: {}".format(value)
    return "1.2M arithmetic iterations; checksum={}".format(value)

def memory_test():
    rows = [{"id": i, "value": (i * 17) % 1009, "label": "GreyPy-λ-{}".format(i % 7)}
            for i in range(65_000)]
    assert len(rows) == 65_000
    assert sum(row["value"] for row in rows) >= 0
    digest = hashlib.sha256(
        "|".join(row["label"] for row in rows).encode("utf-8")
    ).hexdigest()[:16]
    del rows
    gc.collect()
    return "65K structured records allocated, traversed and released; sha256={}".format(digest)

def file_io_test():
    payload = (("GreyPy stress test / Python 3.13 / Привет / λ\n").encode("utf-8")) * 30_000
    with tempfile.TemporaryDirectory(prefix="greypy-stress-") as directory:
        path = Path(directory) / "io.bin"
        path.write_bytes(payload)
        restored = path.read_bytes()
        assert restored == payload
        assert hashlib.sha256(restored).digest() == hashlib.sha256(payload).digest()
    return "{:,} bytes written, read and verified".format(len(payload))

def json_test():
    records = [{"index": i, "active": i % 2 == 0, "name": "тест-{}".format(i)}
               for i in range(12_000)]
    encoded = json.dumps(records, ensure_ascii=False, separators=(",", ":"))
    decoded = json.loads(encoded)
    assert len(decoded) == 12_000
    assert decoded[777]["name"] == "тест-777"
    return "12K JSON objects encoded and decoded; {} UTF-8 bytes".format(len(encoded.encode("utf-8")))

def repeat_test():
    checksums = []
    for run in range(40):
        data = bytes((i * (run + 1)) % 256 for i in range(8192))
        checksums.append(hashlib.sha256(data).digest())
    assert len(set(checksums)) == 40
    return "40 consecutive buffer/hash cycles"

def output_test():
    count = 0
    for i in range(900):
        line = "GreyPy output line {:04d} — Проверка UTF-8 — λ\n".format(i)
        count += len(line.encode("utf-8"))
    assert count > 40_000
    print("[INFO] Output capture target: {:,} bytes".format(count), flush=True)
    return "900 Unicode output lines prepared; {:,} bytes".format(count)

def main():
    print("GreyPy CPython stress suite", sys.version.split()[0], flush=True)
    print("Profile: bounded phone-safe / no third-party packages", flush=True)
    phase("CPU arithmetic", cpu_test)
    phase("Memory allocation and release", memory_test)
    phase("File I/O and integrity", file_io_test)
    phase("JSON serialization", json_test)
    phase("Repeated runtime workload", repeat_test)
    phase("Unicode/output generation", output_test)
    total = time.perf_counter() - START
    print("\nRESULT: PASS — {}/{} phases — {:.2f}s".format(len(RESULTS), len(RESULTS), total), flush=True)
    print("This validates Python-level workloads only; it does not measure iOS background execution.", flush=True)

if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print("\nRESULT: FAIL — {}: {}".format(type(exc).__name__, exc), flush=True)
        raise
