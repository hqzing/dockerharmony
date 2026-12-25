#!/usr/bin/env python3
import argparse
import re
import shlex
from pathlib import Path

MAIN_TARGETS = [
    "soft_musl_src_shared",
    "soft_musl_ldso_shared",
    "soft_musl_hook_shared",
    "soft_musl_src_nossp",
    "soft_musl_src_strncpy",
    "soft_musl_src_optimize",
    "soft_musl_src_ld128",
    "soft_musl_crt",
]
ARCHIVE_TARGETS = {
    "PARAMETER": ("obj/base/startup/init/services/param/base/parameterbase.ninja", "parameter.sources"),
    "FREEBSD": ("obj/third_party/FreeBSD/libc_static.ninja", "freebsd.sources"),
    "OPTIMIZED": ("obj/third_party/optimized-routines/optimized_static.ninja", "optimized.sources"),
    "OPTIMIZE_MATH": ("obj/third_party/optimized-routines/optimize_math.ninja", "optimize_math.sources"),
    "LD128": ("obj/third_party/FreeBSD/ld128_static.ninja", "ld128.sources"),
}

def settings(path):
    result = {}
    for line in path.read_text().splitlines():
        for key in ("defines", "include_dirs", "cflags", "asmflags", "ldflags", "libs"):
            match = re.match(rf"\s*{key} = (.*)$", line)
            if match:
                result[key] = shlex.split(match.group(1).replace("\\$", "$"))
    return result

def build_sources(path):
    for line in path.read_text().splitlines():
        match = re.match(r"build .*: (?:cc|asm) (\S+)", line)
        if match:
            yield match.group(1)

def normalize(value, source_root):
    if source_root:
        source = re.escape(str(source_root))
        value = re.sub(rf"{source}/out/[^/]+/obj/third_party/musl/intermidiates/linux/musl_src_ported", "@BUILD_DIR@", value)
        value = re.sub(rf"{source}/out/[^/]+/obj/third_party/musl/usr/lib/[^/]+", "@BUILD_DIR@/lib", value)
        value = re.sub(rf"{source}/out/[^/]+/obj/third_party/musl/usr/include/", "@SYSROOT@/usr/include/", value)
        value = re.sub(rf"{source}/out/[^/]+/obj/third_party/musl", "@SYSROOT@", value)
        value = value.replace(str(source_root), "@OHOS_ROOT@")
    value = value.replace("../../", "@OHOS_ROOT@/")
    value = re.sub(r"/[^ =]*?/OpenHarmony-v[^/]+/OpenHarmony", "@OHOS_ROOT@", value)
    value = re.sub(r"/[^ =]*?/OpenHarmony", "@OHOS_ROOT@", value)
    value = value.replace("obj/third_party/musl/intermidiates/linux/musl_src_ported", "@BUILD_DIR@")
    value = value.replace("obj/third_party/musl/usr/include/", "@SYSROOT@/usr/include/")
    value = value.replace("obj/third_party/musl", "@SYSROOT@")
    value = value.replace("obj/out/", "@BUILD_DIR@/unused/")
    value = re.sub(r"@OHOS_ROOT@/out/[^/]+/@BUILD_DIR@", "@BUILD_DIR@", value)
    value = re.sub(r"@OHOS_ROOT@/out/[^/]+/@SYSROOT@", "@SYSROOT@", value)
    value = re.sub(r"/[^ ]*?/out/[^/]+/obj/third_party/musl/intermidiates/linux/musl_src_ported", "@BUILD_DIR@", value)
    value = re.sub(r"/[^ ]*?/out/[^/]+/obj/third_party/musl/usr/lib/[^/]+", "@BUILD_DIR@/lib", value)
    value = re.sub(r"/[^ ]*?/OpenHarmony/out/[^/]+/obj/third_party/musl/usr/include/", "@SYSROOT@/usr/include/", value)
    value = re.sub(r"/[^ ]*?/OpenHarmony", "@OHOS_ROOT@", value)
    return value

def filtered(values, kind, source_root):
    result = []
    for original in values:
        value = normalize(original, source_root)
        if kind == "main_defines" and value in {"-D_GNU_SOURCE", "-D__GNU_SOURCE=1"}:
            continue
        if kind == "cflags" and value in {"-flto", "-fno-lto"}:
            continue
        if kind == "ldflags":
            if value in {"-nostdlib", "-ldl", "-lpthread", "-lunwind", "-lclang_rt.builtins"}:
                continue
            if value.startswith("-L") or value.endswith(".a"):
                continue
            if value.startswith("--target="):
                continue
            value = value.replace("@SYSROOT@/intermidiates/linux/musl_src_ported", "@BUILD_DIR@")
        result.append(value)
    return result

def write_config(output, name, values):
    output.append(f"{name}={shlex.quote(' '.join(values))}")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("gn_out", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    root = args.gn_out.resolve()
    source_root = root.parent.parent
    args_gn = root / "args.gn"
    if args_gn.exists():
        args_text = args_gn.read_text()
        for argument, directory in (("device_path", "device"), ("product_path", "vendor")):
            match = re.search(rf'^{argument}\s*=\s*"(.*)/{directory}/', args_text, re.MULTILINE)
            if match:
                source_root = match.group(1)
                break
    args.output.mkdir(parents=True, exist_ok=True)

    main_settings = []
    sources = set()
    for target in MAIN_TARGETS:
        path = root / "obj/third_party/musl" / f"{target}.ninja"
        if not path.exists():
            continue
        main_settings.append(settings(path))
        for source in build_sources(path):
            prefixes = ["../../third_party/musl/", "obj/third_party/musl/intermidiates/linux/musl_src_ported/"]
            for prefix in prefixes:
                if source.startswith(prefix):
                    source = source[len(prefix):]
                    break
            else:
                raise ValueError(f"Unexpected source in {path}: {source}")
            sources.add(source)
    main_source_count = len(sources)
    (args.output / "musl.sources").write_text("".join(f"{s}\n" for s in sorted(sources)))

    config = ["# Generated from GN output by extract-musl-config.py."]
    for key in ("defines", "include_dirs"):
        values = []
        for item in main_settings:
            values.extend(filtered(item.get(key, []), "main_defines" if key == "defines" else "includes", source_root))
        write_config(config, f"GN_MUSL_{key.upper()}", list(dict.fromkeys(values)))

    link = root / "obj/third_party/musl/soft_libc_musl_shared.ninja"
    link_text = link.read_text()
    write_config(config, "GN_MUSL_LDFLAGS", filtered(settings(link).get("ldflags", []), "ldflags", source_root))
    write_config(config, "GN_MUSL_LIBS", filtered(settings(link).get("libs", []), "libs", source_root))

    for name, (relative, filename) in ARCHIVE_TARGETS.items():
        path = root / relative
        optional_archives = {
            "OPTIMIZE_MATH": "liboptimize_math.a",
            "LD128": "libld128_static.a",
        }
        if name in optional_archives and optional_archives[name] not in link_text:
            path = Path("/__not_linked__")
        if not path.exists():
            (args.output / filename).write_text("")
            for key, variable in (("defines", "DEFINES"), ("include_dirs", "INCLUDES"), ("cflags", "CFLAGS"), ("asmflags", "ASMFLAGS")):
                write_config(config, f"GN_{name}_{variable}", [])
            continue
        current = settings(path)
        sources = {s.removeprefix("../../") for s in build_sources(path)}
        if name == "PARAMETER":
            sources.discard("base/startup/init/services/param/base/param_selinux.c")
            sources.discard("base/startup/init/services/param/adapter/param_selinux.c")
        (args.output / filename).write_text("".join(f"{s}\n" for s in sorted(sources)))
        for key, variable in (("defines", "DEFINES"), ("include_dirs", "INCLUDES"), ("cflags", "CFLAGS"), ("asmflags", "ASMFLAGS")):
            values = filtered(current.get(key, []), "cflags" if key in {"cflags", "asmflags"} else "includes", source_root)
            if name == "PARAMETER":
                values = [v for v in values if v != "-DPARAM_SUPPORT_SELINUX" and "selinux_adapter" not in v]
            write_config(config, f"GN_{name}_{variable}", values)

    path_files = sorted((root / "obj/build/common/musl").glob("ld-musl-*.path"))
    if path_files:
        (args.output / "ld-musl.path").write_text(path_files[0].read_text())
    elif not (args.output / "ld-musl.path").exists():
        raise ValueError(f"No ld-musl-*.path found under {root / 'obj/build/common/musl'}")
    (args.output / "build-config.sh").write_text("\n".join(config) + "\n")
    print(f"{root}: {main_source_count} musl sources -> {args.output}")

if __name__ == "__main__":
    main()
