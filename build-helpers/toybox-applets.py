#!/usr/bin/env python3
import re
import sys

build_dir = sys.argv[1]
enabled = set()
with open(f"{build_dir}/.config") as config:
    for line in config:
        match = re.match(r"CONFIG_([A-Z0-9_]+)=y$", line)
        if match:
            enabled.add(match.group(1))

with open(f"{build_dir}/generated/newtoys.h") as newtoys:
    for line in newtoys:
        match = re.match(r"USE_([A-Z0-9_]+)\((?:NEW|OLD)TOY\(([^,]+),", line)
        if match and match.group(1) in enabled:
            name = match.group(2)
            if name not in {"toybox", "sh", "chcon", "restorecon"}:
                print(name)
