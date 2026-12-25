#!/usr/bin/env python3
import re
import subprocess
import sys

source_dir = sys.argv[1]
out = subprocess.check_output([
    "cc", "-E", "-dM", "-DTOYBOX_EXTENDED_CMD", "-x", "c",
    "-include", "generated/config.h", "/dev/null",
], cwd=source_dir, text=True)
overrides = {
    "CHCON": "0",
    "TOYBOX_LIBCRYPTO": "0",
    "TOYBOX_SELINUX": "0",
    "WGET_LIBTLS": "0",
    "SHA1SUM": "1",
    "SHA224SUM": "1",
    "SHA256SUM": "1",
    "SHA384SUM": "1",
    "SHA512SUM": "1",
}
with open(f"{source_dir}/.config", "w") as config:
    for line in out.splitlines():
        match = re.match(r"#define CFG_([A-Z0-9_]+) (.+)$", line)
        if not match:
            continue
        name, value = match.groups()
        value = overrides.get(name, value)
        if value == "1":
            config.write(f"CONFIG_{name}=y\n")
        elif value == "0":
            config.write(f"# CONFIG_{name} is not set\n")
        else:
            config.write(f"CONFIG_{name}={value}\n")
