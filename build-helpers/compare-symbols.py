#!/usr/bin/env python3
import subprocess
import sys

nm, reference, candidate = sys.argv[1:]

def symbols(path):
    output = subprocess.check_output([nm, "-D", "--defined-only", path], text=True)
    return {line.split()[-1] for line in output.splitlines() if line.split()}

expected = symbols(reference)
actual = symbols(candidate)
missing = sorted(expected - actual)
extra = sorted(actual - expected)
print(f"reference={len(expected)} candidate={len(actual)} missing={len(missing)} extra={len(extra)}")
print("missing:", " ".join(missing[:100]))
print("extra:", " ".join(extra[:100]))
sys.exit(bool(missing or extra))
