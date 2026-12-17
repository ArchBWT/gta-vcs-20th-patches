#!/usr/bin/env python3
"""
Cross-platform patcher for GTA Vice City Stories 20th Anniversary Edition.
Supports Windows and Linux / SteamOS (Proton) using patches.json.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple


SCRIPT_DIR = Path(__file__).resolve().parent
MANIFEST_PATH = SCRIPT_DIR / "patches.json"

DEFAULT_GAME_DIR_NAME = "GTA Vice City Stories 20th Anniversary Edition"
STEAM_APP_ID_GUESSES = ["2767436013"]


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest().lower()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest().lower()


def resolve_ci_path(base: Path, rel: str) -> Optional[Path]:
    """Resolve a relative path case-insensitively on case-sensitive filesystems."""
    cur = base
    for part in Path(rel).parts:
        candidate = cur / part
        if candidate.exists():
            cur = candidate
            continue
        if not cur.is_dir():
            return None
        lower = part.lower()
        match = next((p for p in cur.iterdir() if p.name.lower() == lower), None)
        if match is None:
            return None
        cur = match
    return cur


def is_game_dir(path: Path) -> bool:
    if not path.is_dir():
        return False
    return resolve_ci_path(path, "gta_vcs.exe") is not None


def is_game_running(game_dir: Path) -> bool:
    """Best-effort check whether gta_vcs.exe for target game_dir is currently running."""
    dir_hint = game_dir.resolve().name.lower()
    if os.name == "nt":
        try:
            out = subprocess.check_output(
                ["tasklist", "/FI", "IMAGENAME eq gta_vcs.exe", "/NH"],
                text=True,
                stderr=subprocess.DEVNULL,
            )
            return "gta_vcs.exe" in out.lower()
        except Exception:
            return False
    else:
        proc = Path("/proc")
        if not proc.is_dir():
            return False
        for entry in proc.iterdir():
            if not entry.name.isdigit():
                continue
            try:
                args = [
                    part.decode("utf-8", errors="ignore").lower()
                    for part in (entry / "cmdline").read_bytes().split(b"\x00")
                    if part
                ]
            except OSError:
                continue
            for arg in args:
                if "\n" in arg or "\r" in arg:
                    continue
                if arg == "gta_vcs.exe" or arg.endswith("\\gta_vcs.exe") or arg.endswith("/gta_vcs.exe"):
                    if ("\\" in arg or "/" in arg) and dir_hint and dir_hint not in arg:
                        continue
                    return True
        return False


def discover_game_dirs() -> List[Path]:
    candidates: List[Path] = []
    seen = set()

    def add(p: Path) -> None:
        try:
            rp = p.resolve()
        except OSError:
            rp = p
        if rp not in seen and is_game_dir(p):
            seen.add(rp)
            candidates.append(p)

    add(Path.cwd())
    add(SCRIPT_DIR)
    add(SCRIPT_DIR.parent)

    if os.name == "nt":
        for drive in ("C:", "D:", "E:", "F:"):
            add(Path(f"{drive}\\Games\\{DEFAULT_GAME_DIR_NAME}"))
            add(Path(f"{drive}\\Program Files (x86)\\{DEFAULT_GAME_DIR_NAME}"))
            add(Path(f"{drive}\\Program Files\\{DEFAULT_GAME_DIR_NAME}"))
        add(Path.home() / "Desktop" / DEFAULT_GAME_DIR_NAME)
        add(Path.home() / "Games" / DEFAULT_GAME_DIR_NAME)
    else:
        steam_roots = [
            Path.home() / ".local/share/Steam",
            Path.home() / ".steam/steam",
            Path.home() / ".var/app/com.valvesoftware.Steam/.local/share/Steam",
        ]
        for root in steam_roots:
            compat = root / "steamapps/compatdata"
            if compat.is_dir():
                for prefix in compat.iterdir():
                    drive_c = prefix / "pfx/drive_c"
                    if not drive_c.is_dir():
                        continue
                    for sub in (
                        Path("Games") / DEFAULT_GAME_DIR_NAME,
                        Path("Program Files (x86)") / DEFAULT_GAME_DIR_NAME,
                        Path("Program Files") / DEFAULT_GAME_DIR_NAME,
                    ):
                        add(drive_c / sub)
        wine_prefix = Path.home() / ".wine/drive_c/Games" / DEFAULT_GAME_DIR_NAME
        add(wine_prefix)

    return candidates


def prompt_game_dir() -> Path:
    found = discover_game_dirs()
    if len(found) == 1:
        print(f"[AUTO] Found game directory: {found[0]}")
        return found[0]
    if len(found) > 1:
        print("Found multiple possible game directories:")
        for idx, p in enumerate(found, 1):
            print(f"  [{idx}] {p}")
        choice = input("Select number or paste path to game folder: ").strip()
        if choice.isdigit() and 1 <= int(choice) <= len(found):
            return found[int(choice) - 1]
        if choice:
            p = Path(choice.strip('"').strip("'")).expanduser()
            if is_game_dir(p):
                return p
            raise SystemExit(f"ERROR: gta_vcs.exe not found in: {p}")
        raise SystemExit("Aborted.")

    if not sys.stdin.isatty():
        raise SystemExit("ERROR: Could not auto-detect game directory. Pass --game-dir PATH.")

    raw = input(
        f"Enter path to '{DEFAULT_GAME_DIR_NAME}' (folder containing gta_vcs.exe): "
    ).strip()
    if not raw:
        raise SystemExit("Aborted.")
    p = Path(raw.strip('"').strip("'")).expanduser()
    if not is_game_dir(p):
        raise SystemExit(f"ERROR: gta_vcs.exe not found in: {p}")
    return p


def parse_csv_arg(values: Optional[List[str]]) -> List[str]:
    if not values:
        return []
    out: List[str] = []
    for v in values:
        for part in v.split(","):
            s = part.strip().lower()
            if s:
                out.append(s)
    return out


def find_img_entry(dir_path: Path, target_name: str) -> Tuple[int, int, str]:
    data = dir_path.read_bytes()
    if len(data) % 32 != 0:
        raise RuntimeError(f"Invalid .dir file size: {dir_path} ({len(data)} bytes)")
    want = target_name.lower()
    for off in range(0, len(data), 32):
        sec_off, sec_sz, raw_name = struct.unpack_from("<II24s", data, off)
        name = raw_name.split(b"\x00", 1)[0].decode("latin1", errors="ignore")
        if name.lower() == want:
            return sec_off * 2048, sec_sz * 2048, name
    raise RuntimeError(f"Entry '{target_name}' not found in {dir_path}")


def check_exe_patch_state(buf: bytes, patch: dict) -> str:
    orig_match = 0
    patched_match = 0
    total = len(patch["hunks"])
    for h in patch["hunks"]:
        off = h["offset"]
        orig = bytes.fromhex(h["orig"])
        patched = bytes.fromhex(h["patched"])
        cur = buf[off : off + len(orig)]
        if cur == orig:
            orig_match += 1
        elif cur == patched:
            patched_match += 1
    if patched_match == total:
        return "APPLIED"
    if orig_match == total:
        return "STOCK"
    return "MODIFIED/UNKNOWN"


def atomic_write(path: Path, data: bytes) -> None:
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_bytes(data)
    os.replace(tmp, path)


def load_manifest() -> dict:
    if not MANIFEST_PATH.is_file():
        raise SystemExit(f"ERROR: Missing manifest: {MANIFEST_PATH}")
    return json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))


def all_patch_ids(manifest: dict) -> List[str]:
    ids = [p["id"] for p in manifest["exe"]["patches"]]
    ids.extend(p["id"] for p in manifest["img_patches"])
    ids.extend(c["id"] for c in manifest["configs"])
    return ids


def resolve_selection(
    manifest: dict,
    only_ids: List[str],
    skip_ids: List[str],
    with_dxvk: Optional[bool],
) -> set[str]:
    valid = set(all_patch_ids(manifest))
    unknown = (set(only_ids) | set(skip_ids)) - valid
    if unknown:
        raise SystemExit(f"ERROR: Unknown patch ID(s): {', '.join(sorted(unknown))}\nRun --list to see valid IDs.")

    if only_ids:
        selected = set(only_ids)
    else:
        selected = {p["id"] for p in manifest["exe"]["patches"]}
        selected.update(p["id"] for p in manifest["img_patches"])
        for c in manifest["configs"]:
            default_on = c["default_windows"] if os.name == "nt" else c["default_linux"]
            if default_on:
                selected.add(c["id"])

    if with_dxvk is True:
        selected.add("dxvk")
    elif with_dxvk is False:
        selected.discard("dxvk")

    selected -= set(skip_ids)
    return selected


def cmd_list(manifest: dict) -> int:
    print(f"Patches for {manifest['game']} (v{manifest['version']}):\n")
    print("[Executable patches -> gta_vcs.exe]")
    for p in manifest["exe"]["patches"]:
        print(f"  {p['id']:16s} {p['name']}")
        print(f"  {'':16s} {p['description']}")
    print("\n[Archive patches -> Models/gta3.img]")
    for p in manifest["img_patches"]:
        print(f"  {p['id']:16s} {p['name']}")
        print(f"  {'':16s} {p['description']}")
    print("\n[Config files]")
    for c in manifest["configs"]:
        d_win = "on" if c["default_windows"] else "off (use --with-dxvk)"
        d_lin = "on" if c["default_linux"] else "off"
        print(f"  {c['id']:16s} {c['name']} [default: win={d_win}, linux={d_lin}]")
        print(f"  {'':16s} {c['description']}")
    return 0


def cmd_verify(manifest: dict, game_dir: Path) -> int:
    print(f"Verifying game directory: {game_dir}\n")
    exe_path = resolve_ci_path(game_dir, manifest["exe"]["filename"])
    if exe_path is None:
        print("ERROR: gta_vcs.exe not found.")
        return 1

    exe_bytes = exe_path.read_bytes()
    exe_sha = sha256_bytes(exe_bytes)
    bak_path = exe_path.with_name(exe_path.name + ".bak")
    print(f"gta_vcs.exe      sha256={exe_sha}")
    if bak_path.is_file():
        bak_sha = sha256_file(bak_path)
        bak_ok = "CLEAN MATCH" if bak_sha == manifest["exe"]["clean_sha256"] else "DIFFERS FROM CLEAN"
        print(f"gta_vcs.exe.bak  sha256={bak_sha} ({bak_ok})")
    else:
        print("gta_vcs.exe.bak  (not present)")

    vpatch = manifest["exe"]["pe_text_vsize_patch"]
    vcur = exe_bytes[vpatch["offset"] : vpatch["offset"] + 4].hex()
    print(f"  PE .text VirtualSize bytes @ 0x{vpatch['offset']:x}: {vcur} (patched={vpatch['patched']})")

    for p in manifest["exe"]["patches"]:
        state = check_exe_patch_state(exe_bytes, p)
        print(f"  [{state:16s}] {p['id']:14s} - {p['name']}")

    print()
    for ip in manifest["img_patches"]:
        dir_p = resolve_ci_path(game_dir, ip["dir_path"])
        img_p = resolve_ci_path(game_dir, ip["img_path"])
        if dir_p is None or img_p is None:
            print(f"  [MISSING         ] {ip['id']:14s} - {ip['dir_path']} / {ip['img_path']}")
            continue
        off, sz, real_name = find_img_entry(dir_p, ip["entry_name"])
        with img_p.open("rb") as f:
            f.seek(off)
            chunk = f.read(sz)
        csha = sha256_bytes(chunk)
        if csha == ip["patched_sha256"]:
            state = "APPLIED"
        elif csha == ip["clean_sha256"]:
            state = "STOCK"
        else:
            state = "MODIFIED/UNKNOWN"
        img_bak = img_p.with_name(img_p.name + ".bak")
        print(f"  [{state:16s}] {ip['id']:14s} ({real_name} @ 0x{off:x}, sha256={csha[:12]}...)")
        print(f"  gta3.img.bak     {'present' if img_bak.is_file() else 'not present'}")

    print()
    for cfg in manifest["configs"]:
        src = SCRIPT_DIR / cfg["source"]
        dst = resolve_ci_path(game_dir, cfg["target"])
        if dst is None:
            print(f"  [NOT INSTALLED   ] {cfg['target']}")
        else:
            same = src.read_bytes() == dst.read_bytes()
            print(f"  [{'INSTALLED' if same else 'CUSTOM EXISTS':16s}] {cfg['target']}")

    return 0


def cmd_restore(manifest: dict, game_dir: Path, dry_run: bool) -> int:
    if not dry_run and is_game_running(game_dir):
        print("ERROR: gta_vcs.exe is currently running. Please close the game before restoring.")
        return 1

    print(f"Restoring clean files in: {game_dir}" + (" [DRY RUN]" if dry_run else ""))
    exe_path = resolve_ci_path(game_dir, manifest["exe"]["filename"])
    if exe_path is None:
        print("ERROR: gta_vcs.exe not found.")
        return 1

    exe_bak = exe_path.with_name(exe_path.name + ".bak")
    if exe_bak.is_file():
        bak_sha = sha256_file(exe_bak)
        if bak_sha != manifest["exe"]["clean_sha256"]:
            print(f"WARNING: {exe_bak.name} SHA-256 ({bak_sha}) does not match known clean hash; restoring anyway.")
        if sha256_file(exe_path) == bak_sha:
            print("  [OK] gta_vcs.exe already matches gta_vcs.exe.bak")
        elif not dry_run:
            shutil.copy2(exe_bak, exe_path)
            print(f"  [RESTORED] gta_vcs.exe from {exe_bak.name}")
        else:
            print(f"  [DRY-RUN] Would restore gta_vcs.exe from {exe_bak.name}")
    else:
        print("  [SKIP] gta_vcs.exe.bak not found (cannot restore exe from backup)")

    for ip in manifest["img_patches"]:
        dir_p = resolve_ci_path(game_dir, ip["dir_path"])
        img_p = resolve_ci_path(game_dir, ip["img_path"])
        if dir_p is None or img_p is None:
            continue
        img_bak = img_p.with_name(img_p.name + ".bak")
        off, sz, real_name = find_img_entry(dir_p, ip["entry_name"])
        if img_bak.is_file():
            with img_p.open("rb") as fc, img_bak.open("rb") as fb:
                fc.seek(off)
                fb.seek(off)
                cur_chunk = fc.read(sz)
                bak_chunk = fb.read(sz)
            if cur_chunk == bak_chunk and sha256_bytes(cur_chunk) == ip["clean_sha256"]:
                print(f"  [OK] {img_p.name} ({real_name}) already matches backup")
            elif not dry_run:
                shutil.copy2(img_bak, img_p)
                print(f"  [RESTORED] {img_p.name} from {img_bak.name}")
            else:
                print(f"  [DRY-RUN] Would restore {img_p.name} from {img_bak.name}")
        else:
            with img_p.open("rb") as fc:
                fc.seek(off)
                cur_chunk = fc.read(sz)
            if sha256_bytes(cur_chunk) == ip["patched_sha256"]:
                buf = bytearray(cur_chunk)
                for h in ip["hunks"]:
                    o = h["offset"]
                    orig = bytes.fromhex(h["orig"])
                    patched = bytes.fromhex(h["patched"])
                    if bytes(buf[o : o + len(patched)]) != patched:
                        raise RuntimeError(f"Mismatch reverting hunk 0x{o:x} in {real_name}")
                    buf[o : o + len(orig)] = orig
                if sha256_bytes(bytes(buf)) != ip["clean_sha256"]:
                    raise RuntimeError(f"Clean SHA-256 verification failed after reverting {real_name}")
                if not dry_run:
                    with img_p.open("r+b") as fw:
                        fw.seek(off)
                        fw.write(buf)
                        fw.flush()
                        os.fsync(fw.fileno())
                    print(f"  [REVERTED] {real_name} inside {img_p.name} to clean SHA-256")
                else:
                    print(f"  [DRY-RUN] Would revert {real_name} inside {img_p.name}")
            else:
                print(f"  [SKIP] {ip['img_path']}.bak not found and {real_name} is already clean or custom")

    for cfg in manifest["configs"]:
        src = SCRIPT_DIR / cfg["source"]
        dst = resolve_ci_path(game_dir, cfg["target"])
        if dst is None:
            continue
        dst_bak = dst.with_name(dst.name + ".bak")
        if dst_bak.is_file():
            if not dry_run:
                shutil.move(str(dst_bak), str(dst))
                print(f"  [RESTORED] {cfg['target']} from {dst_bak.name}")
            else:
                print(f"  [DRY-RUN] Would restore {cfg['target']} from {dst_bak.name}")
        elif dst.read_bytes() == src.read_bytes():
            if not dry_run:
                dst.unlink()
                print(f"  [REMOVED] {cfg['target']}")
            else:
                print(f"  [DRY-RUN] Would remove {cfg['target']}")

    return 0


def apply_exe_patches(manifest: dict, game_dir: Path, selected: set[str], dry_run: bool) -> None:
    exe_meta = manifest["exe"]
    exe_path = resolve_ci_path(game_dir, exe_meta["filename"])
    if exe_path is None:
        raise RuntimeError(f"Missing {exe_meta['filename']} in {game_dir}")

    chosen_patches = [p for p in exe_meta["patches"] if p["id"] in selected]
    if not chosen_patches:
        print("[EXE] No executable patches selected; skipping gta_vcs.exe.")
        return

    bak_path = exe_path.with_name(exe_path.name + ".bak")
    cur_bytes = exe_path.read_bytes()
    cur_sha = sha256_bytes(cur_bytes)
    clean_sha = exe_meta["clean_sha256"]

    base_bytes: Optional[bytes] = None
    if cur_sha == clean_sha:
        base_bytes = cur_bytes
        if not bak_path.exists():
            if dry_run:
                print(f"[DRY-RUN] Would create backup {bak_path.name}")
            else:
                shutil.copy2(exe_path, bak_path)
                print(f"[BACKUP] Created {bak_path.name} (sha256={clean_sha[:12]}...)")
    elif bak_path.is_file() and sha256_file(bak_path) == clean_sha:
        base_bytes = bak_path.read_bytes()
        print(f"[EXE] Using clean base from {bak_path.name} (sha256={clean_sha[:12]}...)")
    else:
        # Check if all selected patches + PE VirtualSize fix are already present
        vpatch = exe_meta["pe_text_vsize_patch"]
        needs_vsize = any(p.get("uses_cave") for p in chosen_patches)
        all_applied = all(check_exe_patch_state(cur_bytes, p) == "APPLIED" for p in chosen_patches)
        vsize_ok = (not needs_vsize) or (
            cur_bytes[vpatch["offset"] : vpatch["offset"] + 4] == bytes.fromhex(vpatch["patched"])
        )
        if all_applied and vsize_ok:
            print("[EXE] All selected gta_vcs.exe patches are already applied.")
            return
        raise RuntimeError(
            f"gta_vcs.exe SHA-256 ({cur_sha}) does not match expected clean executable ({clean_sha}), "
            f"and no clean {bak_path.name} backup was found. Run --verify for details."
        )

    out = bytearray(base_bytes)
    if any(p.get("uses_cave") for p in chosen_patches):
        vp = exe_meta["pe_text_vsize_patch"]
        o = vp["offset"]
        orig_vp = bytes.fromhex(vp["orig"])
        new_vp = bytes.fromhex(vp["patched"])
        if bytes(out[o : o + len(orig_vp)]) != orig_vp:
            raise RuntimeError(f"PE .text VirtualSize mismatch at 0x{o:x}")
        out[o : o + len(new_vp)] = new_vp

    for p in chosen_patches:
        for h in p["hunks"]:
            o = h["offset"]
            orig = bytes.fromhex(h["orig"])
            patched = bytes.fromhex(h["patched"])
            if len(orig) != len(patched):
                raise RuntimeError(f"Hunk length mismatch in {p['id']} at 0x{o:x}")
            if bytes(out[o : o + len(orig)]) != orig:
                raise RuntimeError(f"Original bytes mismatch in {p['id']} at 0x{o:x}")
            out[o : o + len(patched)] = patched
        print(f"  [PATCH] {p['id']:14s} -> OK ({p['name']})")

    out_bytes = bytes(out)
    if cur_bytes == out_bytes:
        print("[EXE] gta_vcs.exe already up to date (no changes needed).")
        return

    if dry_run:
        print(f"[DRY-RUN] Would write patched {exe_path.name} (new sha256={sha256_bytes(out_bytes)[:12]}...)")
    else:
        atomic_write(exe_path, out_bytes)
        print(f"[EXE] Wrote {exe_path.name} (sha256={sha256_bytes(out_bytes)})")


def apply_img_patches(manifest: dict, game_dir: Path, selected: set[str], dry_run: bool) -> None:
    for ip in manifest["img_patches"]:
        if ip["id"] not in selected:
            continue
        dir_p = resolve_ci_path(game_dir, ip["dir_path"])
        img_p = resolve_ci_path(game_dir, ip["img_path"])
        if dir_p is None or img_p is None:
            raise RuntimeError(f"Missing {ip['dir_path']} or {ip['img_path']} in {game_dir}")

        off, sz, real_name = find_img_entry(dir_p, ip["entry_name"])
        img_bak = img_p.with_name(img_p.name + ".bak")

        with img_p.open("rb") as f:
            f.seek(off)
            cur_chunk = f.read(sz)
        cur_sha = sha256_bytes(cur_chunk)

        if cur_sha == ip["patched_sha256"]:
            print(f"  [PATCH] {ip['id']:14s} -> already applied ({real_name})")
            continue

        if cur_sha != ip["clean_sha256"]:
            raise RuntimeError(
                f"{real_name} in {img_p.name} has unexpected SHA-256 ({cur_sha}); "
                f"expected clean ({ip['clean_sha256']})."
            )

        if not img_bak.exists():
            if dry_run:
                print(f"[DRY-RUN] Would create backup {img_p.name}.bak")
            else:
                print(f"[BACKUP] Copying {img_p.name} -> {img_bak.name} (247 MB)...")
                shutil.copy2(img_p, img_bak)

        buf = bytearray(cur_chunk)
        for h in ip["hunks"]:
            o = h["offset"]
            orig = bytes.fromhex(h["orig"])
            patched = bytes.fromhex(h["patched"])
            if len(orig) != len(patched) or bytes(buf[o : o + len(orig)]) != orig:
                raise RuntimeError(f"Original bytes mismatch in {ip['id']} ({real_name}) at 0x{o:x}")
            buf[o : o + len(patched)] = patched

        new_sha = sha256_bytes(bytes(buf))
        if new_sha != ip["patched_sha256"]:
            raise RuntimeError(f"Post-patch SHA-256 mismatch for {real_name}: {new_sha}")

        if dry_run:
            print(f"[DRY-RUN] Would patch {real_name} in {img_p.name} (sha256={new_sha[:12]}...)")
        else:
            with img_p.open("r+b") as f:
                f.seek(off)
                f.write(buf)
                f.flush()
                os.fsync(f.fileno())
            print(f"  [PATCH] {ip['id']:14s} -> OK ({real_name}, sha256={new_sha[:12]}...)")


def apply_configs(manifest: dict, game_dir: Path, selected: set[str], dry_run: bool) -> None:
    for cfg in manifest["configs"]:
        if cfg["id"] not in selected:
            continue
        src = SCRIPT_DIR / cfg["source"]
        if not src.is_file():
            raise RuntimeError(f"Missing bundled config file: {src}")
        src_bytes = src.read_bytes()

        existing = resolve_ci_path(game_dir, cfg["target"])
        dst = existing if existing is not None else (game_dir / cfg["target"])
        if dst.is_file():
            if dst.read_bytes() == src_bytes:
                print(f"  [CONF ] {cfg['target']:14s} -> already up to date")
                continue
            bak = dst.with_name(dst.name + ".bak")
            if not bak.exists():
                if dry_run:
                    print(f"[DRY-RUN] Would back up existing {dst.name} -> {bak.name}")
                else:
                    shutil.copy2(dst, bak)
                    print(f"[BACKUP] Saved existing {dst.name} -> {bak.name}")
        if dry_run:
            print(f"[DRY-RUN] Would install {cfg['target']}")
        else:
            dst.write_bytes(src_bytes)
            print(f"  [CONF ] {cfg['target']:14s} -> installed")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Install, verify, or restore patches for GTA Vice City Stories 20th Anniversary Edition."
    )
    parser.add_argument("--game-dir", type=Path, help="Path to game directory containing gta_vcs.exe")
    parser.add_argument("--list", action="store_true", help="List all available patches and configs")
    parser.add_argument("--only", action="append", help="Comma-separated list of patch IDs to install")
    parser.add_argument("--skip", action="append", help="Comma-separated list of patch IDs to skip")
    parser.add_argument("--with-dxvk", action="store_true", help="Also install dxvk.conf (useful for Proton or Windows DXVK)")
    parser.add_argument("--no-dxvk", action="store_true", help="Skip installing dxvk.conf")
    parser.add_argument("--dry-run", action="store_true", help="Check files and show planned changes without writing")
    parser.add_argument("--verify", action="store_true", help="Inspect current patch and backup status")
    parser.add_argument("--restore", action="store_true", help="Restore original clean files from backups")

    args = parser.parse_args()
    manifest = load_manifest()

    if args.list:
        return cmd_list(manifest)

    if args.game_dir:
        game_dir = args.game_dir.expanduser()
        if not is_game_dir(game_dir):
            print(f"ERROR: gta_vcs.exe not found in: {game_dir}")
            return 1
    else:
        game_dir = prompt_game_dir()

    if args.verify:
        return cmd_verify(manifest, game_dir)

    if args.restore:
        return cmd_restore(manifest, game_dir, args.dry_run)

    if not args.dry_run and is_game_running(game_dir):
        print("ERROR: gta_vcs.exe is currently running. Please close the game before patching.")
        return 1

    with_dxvk: Optional[bool] = None
    if args.with_dxvk and args.no_dxvk:
        print("ERROR: Cannot pass both --with-dxvk and --no-dxvk.")
        return 1
    if args.with_dxvk:
        with_dxvk = True
    elif args.no_dxvk:
        with_dxvk = False

    selected = resolve_selection(
        manifest,
        parse_csv_arg(args.only),
        parse_csv_arg(args.skip),
        with_dxvk,
    )

    print(f"Target game directory: {game_dir}" + (" [DRY RUN]" if args.dry_run else ""))
    print(f"Selected patches: {', '.join(p for p in all_patch_ids(manifest) if p in selected) or '(none)'}\n")

    try:
        apply_exe_patches(manifest, game_dir, selected, args.dry_run)
        apply_img_patches(manifest, game_dir, selected, args.dry_run)
        apply_configs(manifest, game_dir, selected, args.dry_run)
    except Exception as exc:
        print(f"\nERROR: {exc}")
        return 1

    print("\nDone! Run with --verify anytime to check patch status, or --restore to revert.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
