#!/usr/bin/env python3
"""
Deterministic patcher for 淡漠临时root (v13.01-suki) -> SukiSU Nova Fix (v7).

This script modifies an unmodified upstream APK obtained from 淡漠QWQ on CoolApk:
  1. Applies the minimal 4-byte SigCheck bypass in classes.dex (at 0x31f78) and,
     unless --keep-periodic-job is passed, patches MainActivity.onCreate (at 0x2d3e0)
     to skip registering the 15-minute periodic Job #77, then recalculates DEX
     SHA-1 + Adler-32.
  2. Replaces assets/rootstage.sh with rootstage_v7.sh (always normalized to LF).
  3. Optionally bundles SukiSU Nova's uapi:6 ksud as assets/ksud_nova — accepts
     either a raw ELF binary or directly a SukiSU Nova APK (auto-extracts the
     obfuscated >1 MB lib/arm64-v8a/lib*.so).
  4. Runs zipalign + apksigner (v1/v2/v3) on Linux, macOS, or Windows when
     Android SDK build-tools are available.
  5. Prints exact SHA-256 hashes of every modified entry for 1-to-1 verification.

Zero third-party Python dependencies (Python 3.8+ standard library only).
"""

from __future__ import annotations

import argparse
import hashlib
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile
import zlib

EXPECTED_ORIG_APK_SHA256 = (
    "77c3d32cb7b24a104e2d8410253c6538aa249499ee375c66fc2099fd53f6d556"
)
EXPECTED_ORIG_DEX_SHA256 = (
    "d4b96a5fee0993114e27d94a629b6561f966bd62dd7782fc2e07171dff3dfd80"
)
SIGCHECK_OFFSET = 0x31F78
SIGCHECK_ORIG_WINDOW = bytes.fromhex("380007001a079309")
SIGCHECK_PATCHED_BYTES = bytes.fromhex("00000000")

# MainActivity.onCreate: `if-eqz v0, +0x0048` (0x0e52 -> 0x0e9a) -> `goto/16 +0x0048`
# Skips registering the 15-minute periodic AutoRootJobService (Job #77) & its log line.
JOB77_OFFSET = 0x2D3E0
JOB77_ORIG_WINDOW = bytes.fromhex("3800480013024d00")
JOB77_PATCHED_BYTES = bytes.fromhex("29004800")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def find_tool(name: str) -> str | None:
    is_win = os.name == "nt"
    names = [f"{name}.exe", f"{name}.bat", name] if is_win else [name]

    for n in names:
        found = shutil.which(n)
        if found:
            return found

    sdk_roots: list[pathlib.Path] = []
    for env_var in ("ANDROID_HOME", "ANDROID_SDK_ROOT"):
        val = os.environ.get(env_var)
        if val:
            sdk_roots.append(pathlib.Path(val) / "build-tools")

    home = pathlib.Path.home()
    sdk_roots.extend(
        [
            home / "Android/Sdk/build-tools",
            home / "Library/Android/sdk/build-tools",
            pathlib.Path("/opt/android-sdk/build-tools"),
        ]
    )
    local_app = os.environ.get("LOCALAPPDATA")
    if local_app:
        sdk_roots.append(pathlib.Path(local_app) / "Android/Sdk/build-tools")

    for root in sdk_roots:
        if not root.is_dir():
            continue
        for n in names:
            candidates = sorted(root.glob(f"*/{n}"), reverse=True)
            if candidates:
                return str(candidates[0])
    return None


def load_ksud_nova_bytes(path: pathlib.Path) -> tuple[bytes, str]:
    """Load ksud binary either directly from an ELF file or by auto-extracting from a SukiSU Nova APK."""
    raw = path.read_bytes()
    if raw.startswith(b"\x7fELF"):
        return raw, f"ELF ({path.name})"
    if zipfile.is_zipfile(path):
        with zipfile.ZipFile(path, "r") as zf:
            candidates: list[tuple[int, str, bytes]] = []
            for info in zf.infolist():
                if not (
                    info.filename.startswith("lib/arm64-v8a/lib")
                    and info.filename.endswith(".so")
                    and info.file_size > 1_000_000
                ):
                    continue
                data = zf.read(info.filename)
                if data.startswith(b"\x7fELF") and (
                    b"KernelSU userspace cli" in data or b"com.sukisu.nova" in data
                ):
                    candidates.append((len(data), info.filename, data))
            if not candidates:
                raise ValueError(
                    f"No >1 MB SukiSU Nova ksud ELF found under lib/arm64-v8a/ in {path}"
                )
            candidates.sort(reverse=True)
            _, entry_name, data = candidates[0]
            return data, f"APK entry {entry_name}"
    raise ValueError(
        f"{path} is neither a valid ELF binary nor a SukiSU Nova APK containing ksud."
    )


def patch_classes_dex(orig_dex: bytes, disable_periodic_job: bool = True) -> bytes:
    if len(orig_dex) < SIGCHECK_OFFSET + len(SIGCHECK_ORIG_WINDOW):
        raise ValueError(
            f"classes.dex too small ({len(orig_dex)} B); unsupported APK version."
        )
    window = orig_dex[SIGCHECK_OFFSET : SIGCHECK_OFFSET + len(SIGCHECK_ORIG_WINDOW)]
    if window != SIGCHECK_ORIG_WINDOW:
        raise ValueError(
            f"Unexpected bytes at classes.dex+{hex(SIGCHECK_OFFSET)}: "
            f"got {window.hex()}, expected {SIGCHECK_ORIG_WINDOW.hex()}. "
            "Refusing to patch a mismatched APK version."
        )

    buf = bytearray(orig_dex)
    buf[SIGCHECK_OFFSET : SIGCHECK_OFFSET + 4] = SIGCHECK_PATCHED_BYTES

    if disable_periodic_job:
        jwin = orig_dex[JOB77_OFFSET : JOB77_OFFSET + len(JOB77_ORIG_WINDOW)]
        if jwin != JOB77_ORIG_WINDOW:
            raise ValueError(
                f"Unexpected bytes at classes.dex+{hex(JOB77_OFFSET)}: "
                f"got {jwin.hex()}, expected {JOB77_ORIG_WINDOW.hex()}. "
                "Refusing to patch Job #77 on a mismatched APK version."
            )
        buf[JOB77_OFFSET : JOB77_OFFSET + 4] = JOB77_PATCHED_BYTES

    # Recompute DEX SHA-1 (bytes 12..32 cover [32:]) and Adler-32 (bytes 8..12 cover [12:])
    digest = hashlib.sha1(buf[32:]).digest()
    buf[12:32] = digest
    checksum = zlib.adler32(buf[12:]) & 0xFFFFFFFF
    buf[8:12] = struct.pack("<I", checksum)
    return bytes(buf)


def ensure_keystore(ks_path: pathlib.Path, alias: str, password: str) -> None:
    if ks_path.exists():
        return
    keytool = shutil.which("keytool.exe" if os.name == "nt" else "keytool") or shutil.which("keytool")
    if not keytool:
        raise RuntimeError(
            "keytool not found in PATH; pass an existing --keystore or --no-sign."
        )
    subprocess.run(
        [
            keytool,
            "-genkeypair",
            "-v",
            "-keystore",
            str(ks_path),
            "-alias",
            alias,
            "-keyalg",
            "RSA",
            "-keysize",
            "2048",
            "-validity",
            "10000",
            "-storepass",
            password,
            "-keypass",
            password,
            "-dname",
            "CN=DFR SukiSU Nova Patch, O=Community, C=VN",
        ],
        check=True,
    )


def main() -> int:
    script_dir = pathlib.Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(
        description="Patch 淡漠临时root v13.01-suki APK for SukiSU Nova."
    )
    parser.add_argument(
        "-i",
        "--input",
        required=True,
        type=pathlib.Path,
        help="Path to original unmodified 淡漠临时root v13.01-suki APK.",
    )
    parser.add_argument(
        "-o",
        "--output",
        default=pathlib.Path("df_r_SukiSU_Nova_Fixed.apk"),
        type=pathlib.Path,
        help="Output APK path (default: df_r_SukiSU_Nova_Fixed.apk).",
    )
    parser.add_argument(
        "--rootstage",
        default=script_dir / "rootstage_v7.sh",
        type=pathlib.Path,
        help="Path to patched rootstage script (default: rootstage_v7.sh).",
    )
    parser.add_argument(
        "--keep-periodic-job",
        action="store_true",
        help="Keep the original 15-minute periodic AutoRootJobService (Job #77).",
    )
    parser.add_argument(
        "--ksud-nova",
        "--sukisu-nova-apk",
        dest="ksud_nova",
        default=None,
        type=pathlib.Path,
        help=(
            "Optional fallback SukiSU Nova ksud (uapi: 6): pass either the raw ELF "
            "binary OR the SukiSU Nova APK directly (auto-extracts lib/arm64-v8a/lib*.so)."
        ),
    )
    parser.add_argument(
        "--keystore",
        default=None,
        type=pathlib.Path,
        help="Keystore path for apksigner (auto-generated in temp dir if omitted).",
    )
    parser.add_argument("--ks-alias", default="dfrfix", help="Keystore alias.")
    parser.add_argument("--ks-pass", default="dfrfix2026", help="Keystore password.")
    parser.add_argument(
        "--no-sign",
        action="store_true",
        help="Skip zipalign/apksigner and write unsigned APK directly.",
    )
    args = parser.parse_args()

    if not args.input.is_file():
        print(f"ERROR: input APK not found: {args.input}", file=sys.stderr)
        return 1
    if not args.rootstage.is_file():
        print(f"ERROR: rootstage script not found: {args.rootstage}", file=sys.stderr)
        return 1

    orig_sha = sha256_file(args.input)
    print(f"[1/4] Input APK SHA-256:  {orig_sha}")
    if orig_sha != EXPECTED_ORIG_APK_SHA256:
        print(
            f"WARN: Input APK SHA-256 differs from verified v13.01-suki ({EXPECTED_ORIG_APK_SHA256}).",
            file=sys.stderr,
        )

    raw_rootstage = args.rootstage.read_bytes()
    if b"\r\n" in raw_rootstage:
        print("WARN: Normalizing CRLF -> LF in rootstage script for Android mksh.", file=sys.stderr)
    rootstage_bytes = raw_rootstage.replace(b"\r\n", b"\n")

    ksud_bytes = None
    ksud_source = ""
    if args.ksud_nova is not None:
        if not args.ksud_nova.is_file():
            print(f"ERROR: --ksud-nova/--sukisu-nova-apk not found: {args.ksud_nova}", file=sys.stderr)
            return 1
        ksud_bytes, ksud_source = load_ksud_nova_bytes(args.ksud_nova)

    with tempfile.TemporaryDirectory(prefix="dfr_patch_") as tmp:
        tmp_dir = pathlib.Path(tmp)
        unaligned = args.output if args.no_sign else (tmp_dir / "unaligned.apk")

        with zipfile.ZipFile(args.input, "r") as zin:
            if "classes.dex" not in zin.namelist() or "assets/rootstage.sh" not in zin.namelist():
                print("ERROR: Input APK missing classes.dex or assets/rootstage.sh.", file=sys.stderr)
                return 1
            orig_dex = zin.read("classes.dex")
            if sha256_bytes(orig_dex) != EXPECTED_ORIG_DEX_SHA256:
                print(
                    "WARN: classes.dex SHA-256 differs from verified v13.01-suki.",
                    file=sys.stderr,
                )
            patched_dex = patch_classes_dex(
                orig_dex, disable_periodic_job=not args.keep_periodic_job
            )

            with zipfile.ZipFile(unaligned, "w") as zout:
                for info in zin.infolist():
                    if info.filename.startswith("META-INF/"):
                        continue
                    if info.filename == "classes.dex":
                        data = patched_dex
                    elif info.filename == "assets/rootstage.sh":
                        data = rootstage_bytes
                    elif info.filename == "assets/ksud_nova" and ksud_bytes is not None:
                        continue
                    else:
                        data = zin.read(info.filename)
                    ni = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                    ni.compress_type = info.compress_type
                    ni.external_attr = info.external_attr
                    zout.writestr(ni, data)

                if ksud_bytes is not None:
                    ni = zipfile.ZipInfo("assets/ksud_nova", date_time=(2026, 12, 23, 21, 18, 0))
                    ni.compress_type = zipfile.ZIP_DEFLATED
                    zout.writestr(ni, ksud_bytes)

        print(f"[2/4] Patched classes.dex: {sha256_bytes(patched_dex)} ({len(patched_dex)} B)")
        print(f"[2/4] rootstage.sh:        {sha256_bytes(rootstage_bytes)} ({len(rootstage_bytes)} B)")
        if ksud_bytes is not None:
            print(
                f"[2/4] assets/ksud_nova:    {sha256_bytes(ksud_bytes)} "
                f"({len(ksud_bytes)} B, from {ksud_source})"
            )

        if args.no_sign:
            print(f"[DONE] Unsigned APK written to: {args.output}")
            return 0

        zipalign = find_tool("zipalign")
        apksigner = find_tool("apksigner")
        if not zipalign or not apksigner:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(unaligned, args.output)
            print(
                f"WARN: zipalign/apksigner not found (zipalign={zipalign}, apksigner={apksigner}). "
                f"Wrote unsigned APK to {args.output}.",
                file=sys.stderr,
            )
            return 0

        aligned = tmp_dir / "aligned.apk"
        subprocess.run([zipalign, "-p", "-f", "4", str(unaligned), str(aligned)], check=True)
        subprocess.run([zipalign, "-c", "-p", "4", str(aligned)], check=True)
        print("[3/4] zipalign -p 4: OK")

        ks_path = args.keystore if args.keystore is not None else (tmp_dir / "local_selfsign.keystore")
        ensure_keystore(ks_path, args.ks_alias, args.ks_pass)

        args.output.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(
            [
                apksigner,
                "sign",
                "--ks",
                str(ks_path),
                "--ks-key-alias",
                args.ks_alias,
                "--ks-pass",
                f"pass:{args.ks_pass}",
                "--key-pass",
                f"pass:{args.ks_pass}",
                "--v1-signing-enabled",
                "true",
                "--v2-signing-enabled",
                "true",
                "--v3-signing-enabled",
                "true",
                "--out",
                str(args.output),
                str(aligned),
            ],
            check=True,
        )
        subprocess.run([apksigner, "verify", str(args.output)], check=True)
        print(f"[4/4] Signed & verified APK: {args.output}")
        print(f"      Output APK SHA-256:    {sha256_file(args.output)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
