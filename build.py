#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Build SKey locally from the supported, user-supplied EVKey bundle."""
import argparse
import shutil
import hashlib
from pathlib import Path
import plistlib
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent
SOURCE_HASH = "2d03e2be0b94d819b0ccd83b4f10314db9063593c53ce37291c58017c947bb68"
VERSION = "0.4.0"
LIBRARY = "@executable_path/../Frameworks/SKeyFeatures.dylib"
PATCHES = {
    0x0100000C: (0x179E4, bytes.fromhex("cd a8 00 94"), bytes.fromhex("1f 20 03 d5")),
    0x01000007: (0x17BB8, bytes.fromhex("e8 d7 bc 02 00"), bytes.fromhex("0f 1f 44 00 00")),
}


def run(*args, capture=False):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE if capture else None).stdout


def add_features(original):
    data = bytearray(original)
    if hashlib.sha256(original).hexdigest() != SOURCE_HASH:
        raise ValueError("Expected the supported EVKey 3.3.8 Universal executable.")
    name = LIBRARY.encode() + b"\0"
    size = (24 + len(name) + 7) & ~7
    load = struct.pack("<6I", 0xC, size, 24, 0, 0, 0) + name.ljust(size - 24, b"\0")
    _, slices = struct.unpack_from(">2I", data)
    for index in range(slices):
        cpu, _, start, _, _ = struct.unpack_from(">5I", data, 8 + index * 20)
        relative, before, after = PATCHES[cpu]
        patch_at = start + relative
        if data[patch_at:patch_at + len(before)] != before:
            raise ValueError("Unexpected startup instruction.")
        data[patch_at:patch_at + len(before)] = after
        ncommands, used = struct.unpack_from("<2I", data, start + 16)
        end = start + 32 + used
        command_at = start + 32
        section_offsets = []
        for _ in range(ncommands):
            kind, command_size = struct.unpack_from("<2I", data, command_at)
            if kind == 0x19:
                count = struct.unpack_from("<I", data, command_at + 64)[0]
                for section in range(count):
                    offset = struct.unpack_from("<I", data, command_at + 72 + section * 80 + 48)[0]
                    if offset:
                        section_offsets.append(offset)
            command_at += command_size
        if command_at != end or end + size > start + min(section_offsets) or any(data[end:end + size]):
            raise ValueError("Insufficient safe load-command space.")
        data[end:end + size] = load
        struct.pack_into("<2I", data, start + 16, ncommands + 1, used + size)
    return data


def add_brand(icon, resources, temporary):
    iconset = temporary / "SKey.iconset"
    iconset.mkdir()
    run("sips", "-s", "format", "png", icon, "--out", resources / "SussyDevMark.png", capture=True)
    for base in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            suffix = "@2x" if scale == 2 else ""
            filename = iconset / f"icon_{base}x{base}{suffix}.png"
            run("sips", "-s", "format", "png", "-z", str(base * scale), str(base * scale),
                icon, "--out", filename, capture=True)
    run("iconutil", "-c", "icns", iconset, "-o", resources / "SKey.icns")


def build(source, output, icon, verify_engine=False):
    source_binary = source / "Contents/MacOS/EVKey"
    binary = add_features(source_binary.read_bytes())
    if output.exists() or output.suffix != ".app":
        raise ValueError("Choose a new output path ending in .app.")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".skey-build-", dir=output.parent) as directory:
        temporary = Path(directory)
        app = temporary / "SKey.app"
        run("ditto", source, app)
        contents = app / "Contents"
        (contents / "MacOS/EVKey").write_bytes(binary)
        frameworks = contents / "Frameworks"
        frameworks.mkdir(exist_ok=True)
        library = frameworks / "SKeyFeatures.dylib"
        swift_sources = sorted((ROOT / "src").glob("*.swift"))
        slices = []
        for arch in ("arm64", "x86_64"):
            bridge = temporary / f"bridge-{arch}.o"
            component = temporary / f"SKeyFeatures-{arch}.dylib"
            run("xcrun", "clang++", "-std=c++17", "-O2", "-fobjc-arc", "-c",
                "-arch", arch, "-mmacosx-version-min=12.0",
                f"-DSKEY_VERIFY_ENGINE={int(verify_engine)}", ROOT / "src/EngineBridge.mm", "-o", bridge)
            run("xcrun", "swiftc", "-O", "-swift-version", "5", "-parse-as-library", "-emit-library",
                "-target", f"{arch}-apple-macosx12.0", "-module-name", "SKeyFeatures",
                "-Xlinker", "-install_name", "-Xlinker", LIBRARY,
                *swift_sources, bridge, "-o", component)
            slices.append(component)
        run("lipo", "-create", *slices, "-output", library)
        info_file = contents / "Info.plist"
        info = plistlib.loads(info_file.read_bytes())
        bundle_id = "local.evkey.runloopfix.ve"
        if verify_engine:
            bundle_id += ".verify"
        info.update(CFBundleName="SKey", CFBundleDisplayName="SKey",
                    CFBundleIdentifier=bundle_id, CFBundleShortVersionString=VERSION,
                    CFBundleVersion="10", LSMinimumSystemVersion="12.0")
        if icon is not None:
            add_brand(icon, contents / "Resources", temporary)
            info["CFBundleIconFile"] = "SKey.icns"
        if not verify_engine:
            shutil.copy2(ROOT / "LICENSE", contents / "Resources" / "SKey-LICENSE.txt")
        info_file.write_bytes(plistlib.dumps(info))
        entitlements = temporary / "entitlements.plist"
        entitlements.write_bytes(run("codesign", "-d", "--entitlements", ":-", source, capture=True))
        plistlib.loads(entitlements.read_bytes())
        run("codesign", "--force", "--sign", "-", library)
        run("codesign", "--force", "--sign", "-", "--entitlements", entitlements, app)
        run("codesign", "--verify", "--deep", "--strict", app)
        app.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="User-supplied EVKey 3.3.8 Universal bundle")
    parser.add_argument("--output", type=Path, default=Path("build/SKey.app"))
    parser.add_argument("--brand-icon", type=Path, default=ROOT / "resources" / "SussyDev.png",
                        help="Path to a square PNG icon")
    parser.add_argument("--verify-engine", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    try:
        build(args.source.resolve(), args.output.resolve(), args.brand_icon.resolve(), args.verify_engine)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Build failed: {error}\n")
    print(args.output.resolve())
