"""Build, verify, stage and install the NGD diagnostics package."""

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import tempfile
import time
import zipfile


ROOT = Path(__file__).resolve().parents[1]
MOD = "NightCityGangDominion"
MODS_DIR = Path("bin/x64/plugins/cyber_engine_tweaks/mods")
LAB = ROOT / "game" / MODS_DIR / "NightCityGangDominionLab"
CET = ROOT / "engine/cet"
CORE_FILES = (
    "ngd_corp_registry.lua", "ngd_corporate.lua", "ngd_corp_field.lua",
    "ngd_battle.lua", "ngd_front.lua", "ngd_relay.lua", "ngd_transport.lua",
    "ngd_convoy.lua", "ngd_freight.lua", "ngd_fleet.lua", "ngd_routes.lua",
    "ngd_supply.lua", "ngd_depot.lua",
    "core.lua", "ngd_archetypes.lua", "ngd_records.lua", "ngd_assignments.lua", "ngd_career.lua", "ngd_field.lua", "ngd_incidents.lua", "ngd_interactions.lua",
    "ngd_logistics.lua", "ngd_missions.lua", "ngd_mobile.lua", "ngd_network.lua", "ngd_registry.lua",
    "ngd_tactics.lua", "ngd_territory.lua", "ngd_threats.lua", "ngd_objectives.lua", "ngd_waves.lua", "ngd_personnel.lua", "ngd_recon.lua", "ngd_sortie.lua",
)
PAYLOAD_FILES = {*CORE_FILES, "init.lua", "ngd_cet_diagnostics.lua"}
MANIFEST = "manifest.json"
INSTALL_NOTICE = "CET_README_RU.md"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def staging_directory(path):
    path = path.resolve()
    if any((parent / "bin/x64/Cyberpunk2077.exe").is_file() for parent in (path, *path.parents)):
        raise ValueError("Choose a staging or output directory outside the game")
    return path


def build(output_dir):
    output_dir = staging_directory(output_dir)
    sources = {path.name: path.read_bytes() for path in CET.glob("*.lua")}
    sources.update({name: (LAB / name).read_bytes() for name in CORE_FILES})
    if sources.keys() != PAYLOAD_FILES:
        raise ValueError("Unexpected CET source inventory")
    version = re.search(rb'^local release = "(\d+\.\d+\.\d+)"\r?$', sources["init.lua"], re.M)
    if version is None:
        raise ValueError("CET release version missing")
    spec = {
        "format": 1, "mod": MOD, "version": version[1].decode("ascii"),
        "mode": "read-only", "game": "2.51", "cet": "1.39.2",
        "files": {name: digest(data) for name, data in sorted(sources.items())},
    }
    files = {f"{MOD}/{name}": data for name, data in sources.items()}
    files[f"{MOD}/{MANIFEST}"] = (json.dumps(spec, indent=2) + "\n").encode("utf-8")
    files[INSTALL_NOTICE] = (ROOT / INSTALL_NOTICE).read_bytes()

    output_dir.mkdir(parents=True, exist_ok=True)
    archive = output_dir / f"{MOD}-{spec['version']}-cet.zip"
    with tempfile.TemporaryDirectory(dir=output_dir) as directory:
        staged = Path(directory) / archive.name
        with zipfile.ZipFile(staged, "w", zipfile.ZIP_DEFLATED) as package:
            for name, data in sorted(files.items()):
                entry = zipfile.ZipInfo(name)
                entry.external_attr = 0o100644 << 16
                package.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        read_package(staged)
        staged.replace(archive)
    print(f"{archive}  SHA-256 {digest(archive.read_bytes())}")


def read_package(archive):
    expected = {f"{MOD}/{name}" for name in PAYLOAD_FILES | {MANIFEST}} | {INSTALL_NOTICE}
    with zipfile.ZipFile(archive) as package:
        entries = package.infolist()
        if {entry.filename for entry in entries} != expected or len(entries) != len(expected):
            raise ValueError("Archive inventory mismatch")
        if any(entry.file_size > 2 * 1024 * 1024 for entry in entries) or package.testzip():
            raise ValueError("Archive size or CRC check failed")
        files = {name: package.read(f"{MOD}/{name}") for name in PAYLOAD_FILES | {MANIFEST}}
    spec = json.loads(files[MANIFEST])
    if not isinstance(spec, dict) or (spec.get("format"), spec.get("mod"), spec.get("mode")) != (1, MOD, "read-only"):
        raise ValueError("Manifest identity mismatch")
    if spec.get("files") != {name: digest(files[name]) for name in PAYLOAD_FILES}:
        raise ValueError("Manifest file digest mismatch")
    return files


def publish(files, parent, mod=MOD):
    target = parent / mod
    if target.exists() or target.is_symlink() or target.is_junction():
        raise FileExistsError(f"Existing mod folder: {target}")
    with tempfile.TemporaryDirectory(dir=parent, prefix=".ngd-stage-") as temporary:
        stage = Path(temporary) / mod
        stage.mkdir()
        for name, data in files.items():
            path = stage / PurePosixPath(name)
            path.write_bytes(data)
            if digest(path.read_bytes()) != digest(data):
                raise OSError(f"Staging readback failed: {name}")
        stage.rename(target)
    print(target)


def installed_mods(game_root):
    root = game_root.resolve(strict=True)
    parent = root / MODS_DIR
    exe = root / "bin/x64/Cyberpunk2077.exe"
    cet = root / "bin/x64/plugins/cyber_engine_tweaks.asi"
    if not exe.is_file() or not cet.is_file() or not parent.is_dir():
        raise ValueError("Select a Cyberpunk installation with CET")
    if parent != parent.resolve() or exe != exe.resolve() or cet != cet.resolve():
        raise ValueError("Redirected install paths are not supported")
    return parent


def rollback(archive, parent, backup_parent):
    files = read_package(archive)
    target = parent / MOD
    if not target.is_dir() or target != target.resolve():
        raise ValueError("NGD installation not found")
    for name, data in files.items():
        path = target / name
        if path != path.resolve() or not path.is_file() or path.read_bytes() != data:
            raise ValueError(f"Installed file differs from package: {name}")
    game_root = parent.parents[len(MODS_DIR.parts) - 1]
    backup_parent = backup_parent.resolve()
    if backup_parent.is_relative_to(game_root):
        raise ValueError("Choose a rollback folder outside the game")
    backup_parent.mkdir(parents=True, exist_ok=True)
    backup = backup_parent / f"{MOD}-{time.time_ns()}"
    target.rename(backup)
    print(backup)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    build_parser = sub.add_parser("build")
    build_parser.add_argument("--output", type=Path, default=ROOT / "dist")
    sub.add_parser("verify").add_argument("archive", type=Path)
    stage = sub.add_parser("stage")
    stage.add_argument("archive", type=Path)
    stage.add_argument("directory", type=Path)
    for command in ("deploy", "rollback"):
        operation = sub.add_parser(command, help="requires approval and a closed game")
        operation.add_argument("archive", type=Path)
        operation.add_argument("--game-root", type=Path, required=True)
        if command == "rollback":
            operation.add_argument("--backup-dir", type=Path, required=True)
    args = parser.parse_args()

    try:
        if args.command == "build":
            build(args.output)
        elif args.command == "verify":
            files = read_package(args.archive)
            print(f"Verified {len(files)} mod-owned files")
        elif args.command == "stage":
            files = read_package(args.archive)
            directory = staging_directory(args.directory)
            directory.mkdir(parents=True, exist_ok=True)
            publish(files, directory)
        elif args.command == "deploy":
            publish(read_package(args.archive), installed_mods(args.game_root))
        else:
            rollback(args.archive, installed_mods(args.game_root), args.backup_dir)
    except (OSError, ValueError, zipfile.BadZipFile) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
