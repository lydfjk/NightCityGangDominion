"""Compile-check and package the standalone game adapter. Never overwrite another mod."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile
from datetime import datetime
import package
from corporate_pilot import audit

ROOT = package.ROOT
NAME = "NightCityCorporateWar"
CET = package.MODS_DIR / NAME
RED = Path("r6/scripts") / NAME
LIVE = ROOT / "engine/corp_live"
ARCHIVE = ROOT / "dist" / (NAME + "-1.0.1.zip")


def payload():
    files = [LIVE / name for name in ("init.lua", "ngd_live.lua", "ngd_live_world.lua", "ngd_posts.lua")]
    files += [ROOT / "engine/corporate/ngd_corp_records.lua", ROOT / "engine/pilot/ngd_codeware.lua"]
    files += [package.LAB / name for name in ("ngd_corp_registry.lua", "ngd_corporate.lua")]
    gate = LIVE / "NGDCorpGate.reds"
    return {CET / f.name: f.read_bytes() for f in files} | {RED / gate.name: gate.read_bytes()}


def check_closed():
    if os.name != "nt":
        raise RuntimeError("Installation requires Windows")
    proc = subprocess.run(["tasklist.exe", "/FI", "IMAGENAME eq Cyberpunk2077.exe", "/FO", "CSV", "/NH"],
                          capture_output=True, check=True)
    if b"cyberpunk2077.exe" in proc.stdout.lower():
        raise RuntimeError("Exit the game first")


def compile_gate(game, files, compiler):
    with tempfile.TemporaryDirectory(dir=ROOT / ".local") as folder:
        out = Path(folder) / "test.redscripts"
        gate = Path(folder) / "NGDCorpGate.reds"
        gate.write_bytes(files[RED / gate.name])
        command = [compiler, "compile", "-s", gate, "-s", game / "red4ext/plugins/Codeware/Scripts"]
        scripts = game / "r6/scripts"
        if scripts.is_dir():
            for entry in scripts.iterdir():
                if entry.name != NAME and (entry.is_dir() or entry.suffix == ".reds"):
                    command += ["-s", entry]
        subprocess.run([*command, "-b", game / "r6/cache/final.redscripts", "-o", out], check=True)
        if not out.is_file() or out.stat().st_size == 0:
            raise RuntimeError("Missing compiler output")


def build(files):
    ARCHIVE.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(ARCHIVE, "w") as z:
        for name, data in sorted(files.items()):
            z.writestr(zipfile.ZipInfo(name.as_posix()), data, zipfile.ZIP_DEFLATED)
    with zipfile.ZipFile(ARCHIVE) as z:
        if {Path(n): z.read(n) for n in z.namelist()} != files:
            raise ValueError("Archive mismatch")
    print(ARCHIVE, package.digest(ARCHIVE.read_bytes()))


def verify(game, files):
    for path, data in files.items():
        if (game / path).read_bytes() != data:
            raise ValueError("Readback failed: " + str(path))
    print("Verified", len(files), "files")


def move_aside(game, dirs):
    dest = ROOT / ".local/backups" / (NAME + "-" + datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    for sub in dirs:
        target = dest / sub
        target.parent.mkdir(parents=True, exist_ok=True)
        (game / sub).rename(target)
    print("Moved aside to", dest)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("game", type=Path)
    cli.add_argument("--compiler", type=Path, default=ROOT / ".local/framework-candidates/redscript-cli.exe")
    action = cli.add_mutually_exclusive_group()
    action.add_argument("--install", action="store_true")
    action.add_argument("--remove", action="store_true")
    action.add_argument("--verify", action="store_true")
    action.add_argument("--verify-archive", type=Path, metavar="ZIP",
                        help="Compare the installation with a built package even if the lab has moved on")
    args = cli.parse_args()
    game = args.game.resolve(strict=True)
    if not (game / "bin/x64/Cyberpunk2077.exe").is_file():
        raise ValueError("Unknown game directory")
    dirs = [RED, CET]
    for sub in dirs:
        if (game / sub).resolve() != game / sub:
            raise ValueError("Unexpected link: " + str(sub))
    files = payload()
    if args.verify_archive:
        with zipfile.ZipFile(args.verify_archive) as archive:
            if sorted(archive.namelist()) != sorted(name.as_posix() for name in files):
                raise ValueError("Unexpected archive inventory")
            released = {path: archive.read(path.as_posix()) for path in files}
        verify(game, released)
        for path, data in files.items():
            if data != released[path]:
                print("Source differs from this release:", path)
        return
    if args.verify:
        return verify(game, files)
    if args.remove:
        check_closed()
        if not all((game / path).is_file() for path in files):
            raise ValueError("Incomplete installation")
        return move_aside(game, dirs)
    if args.install:
        check_closed()
        if any((game / sub).exists() for sub in dirs):
            raise ValueError("Destination already in use")
        for dep in ("bin/x64/plugins/cyber_engine_tweaks.asi", "engine/tools/scc.exe",
                    "red4ext/plugins/Codeware/Codeware.dll"):
            if not (game / dep).is_file():
                raise ValueError("Missing " + dep)
    audit(game)
    (ROOT / ".local").mkdir(exist_ok=True)
    compile_gate(game, files, args.compiler)
    build(files)
    if args.install:
        check_closed()
        created = []
        try:
            for sub in dirs:
                (game / sub).mkdir(parents=True, exist_ok=False)
                created.append(sub)
            for path, data in files.items():
                with (game / path).open("xb") as dest:
                    dest.write(data)
            verify(game, files)
        except BaseException:
            move_aside(game, created)
            raise


if __name__ == "__main__":
    main()
