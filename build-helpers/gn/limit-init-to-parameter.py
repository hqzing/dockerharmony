#!/usr/bin/env python3
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = json.loads(path.read_text())
if data["component"]["name"] != "init":
    raise ValueError(f"Unexpected component in {path}")
targets = [
    "//base/startup/init/services/param/base:parameterbase",
    "//base/startup/init/services/param/base:parameterbase_noflto",
]
build = data["component"]["build"]
inner_kits = [kit for kit in build.get("inner_kits", []) if kit.get("name") in targets]
if len(inner_kits) != len(targets):
    raise ValueError(f"Parameter inner kits not found in {path}")
data["component"]["build"] = {
    "sub_component": targets,
    "inner_kits": inner_kits,
}
path.write_text(json.dumps(data, indent=2) + "\n")
