#!/usr/bin/env python3
import argparse
import difflib
import json
import re
from pathlib import Path

SEPARATOR = "============================================================\n"
SOFTWARE_HEADING = "Notices for software(s):"
FILE_HEADING = "Notices for file(s):"

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--notice", default="NOTICE.txt")
parser.add_argument("--claims")
parser.add_argument("--arch")
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
root = Path(__file__).resolve().parent.parent
notice_path = root / args.notice
metadata = json.loads((root / "build-helpers/notice.json").read_text())

def shell_values(path):
    values = {}
    for line in path.read_text().splitlines():
        match = re.match(r"^([A-Z0-9_]+)=([^#]+)$", line)
        if match:
            values[match.group(1)] = match.group(2)
    return values

versions = shell_values(root / "scripts/common.sh")
arches = []
current_arch = None
for line in (root / "scripts/arch.sh").read_text().splitlines():
    match = re.match(r"^    ([a-z0-9_]+)\)$", line)
    if match:
        current_arch = match.group(1)
        arches.append([current_arch, None])
    elif current_arch and line.strip().startswith("MUSL_ARCH="):
        arches[-1][1] = line.strip().split("=", 1)[1]
        current_arch = None
arches = [(arch, musl_arch) for arch, musl_arch in arches if musl_arch]

claims_path = Path(args.claims) if args.claims else None
if claims_path is None:
    candidates = sorted((root / ".build/notice").glob("claims-*.tsv"))
    if not candidates:
        raise SystemExit("no claims files; run scripts/build-rootfs.sh first")
    arm64_claims = root / ".build/notice/claims-arm64.tsv"
    claims_path = arm64_claims if arm64_claims.exists() else candidates[0]
if not claims_path.is_absolute():
    claims_path = root / claims_path
claims_arch = args.arch
if claims_arch is None:
    match = re.fullmatch(r"claims-([a-z0-9_]+)\.tsv", claims_path.name)
    claims_arch = match.group(1) if match else None
if claims_arch is not None and claims_arch not in {arch for arch, _ in arches}:
    raise SystemExit(f"unsupported architecture for NOTICE claims: {claims_arch}")

file_claims = {}
for line in claims_path.read_text().splitlines():
    component, path = line.split("\t", 1)
    file_claims.setdefault(component, set()).add(path)

mapped_components = set()
for section in metadata:
    mapped_components.update(section["claims"])
missing = sorted(set(file_claims) - mapped_components - {"internal"})
if missing:
    raise SystemExit(f"components missing from notice.json: {', '.join(missing)}")

def expand_path(path, section_arches):
    selected = [(arch, musl_arch) for arch, musl_arch in arches
                if section_arches is None or arch in section_arches]
    if re.fullmatch(r"/lib/ld-musl-[^/]+\.so\.1", path):
        return {f"/lib/ld-musl-{musl_arch}.so.1" for _, musl_arch in selected}
    if re.fullmatch(r"/etc/ld-musl-[^/]+\.path", path):
        return {f"/etc/ld-musl-{musl_arch}.path" for _, musl_arch in selected}
    if re.fullmatch(r"/etc/ld-musl-namespace-[^/]+\.ini", path):
        return {f"/etc/ld-musl-namespace-{musl_arch}.ini" for _, musl_arch in selected}
    return {path}

def files_for(section):
    paths = set()
    section_arches = section.get("arches")
    for component in section["claims"]:
        for path in file_claims.get(component, set()):
            paths.update(expand_path(path, section_arches))
    return sorted(paths)

def update_section(body, section):
    for software, variable in section.get("versions", {}).items():
        pattern = rf"(?m)^(Software: {re.escape(software)}\nVersion: )[^\n]*"
        body, count = re.subn(pattern, rf"\g<1>{versions[variable]}", body)
        if count != 1:
            raise SystemExit(f"cannot update version for {software}")
    return body

original = notice_path.read_text()
segments = original.split(SEPARATOR)
matched = set()
for index, segment in enumerate(segments):
    if SOFTWARE_HEADING not in segment:
        continue
    body = segment[segment.index(SOFTWARE_HEADING):]
    section = None
    for candidate in metadata:
        if re.search(rf"(?m)^Software: {re.escape(candidate['match'])}$", body) or (
            candidate["match"] == "Mozilla CA Certificate Bundle"
            and re.search(r"(?m)^Mozilla CA Certificate Bundle$", body)
        ):
            section = candidate
            break
    if section is None:
        continue
    matched.add(section["match"])
    body = update_section(body, section)
    paths = files_for(section)
    section_arches = section.get("arches")
    if not paths and claims_arch and section_arches and claims_arch not in section_arches:
        file_index = segment[:segment.index(SOFTWARE_HEADING)]
    else:
        if not paths:
            raise SystemExit(f"no files mapped for {section['match']}")
        file_index = FILE_HEADING + "\n" + "\n".join(paths) + "\n"
        file_index += "------------------------------------------------------------\n"
    segments[index] = file_index + body

missing_sections = sorted({section["match"] for section in metadata} - matched)
if missing_sections:
    raise SystemExit(f"sections missing from NOTICE.txt: {', '.join(missing_sections)}")
updated = SEPARATOR.join(segments)

if updated == original:
    print("NOTICE.txt is up to date")
    raise SystemExit(0)
if args.check:
    diff = difflib.unified_diff(
        original.splitlines(), updated.splitlines(),
        fromfile=str(notice_path), tofile=str(notice_path), lineterm="",
    )
    print("\n".join(diff))
    raise SystemExit("NOTICE.txt is out of date; run python3 build-helpers/update_notice.py")
notice_path.write_text(updated)
print(f"updated {notice_path.relative_to(root)}")
