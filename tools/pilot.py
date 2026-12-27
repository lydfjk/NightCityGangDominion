"""Stage, install or roll back the separate B1/B2 pilot."""
import argparse
import json
from pathlib import Path
import time
import zipfile
import package

NAME = "NightCityGangDominionPilot"
FILES = ("init.lua", "ngd_codeware.lua", "ngd_pilot.lua", "ngd_team.lua", "ngd_exercise.lua")


def payload():
    files = {name: (package.ROOT / "engine/pilot" / name).read_bytes() for name in FILES}
    for name in ("ngd_recon.lua", "ngd_records.lua", "ngd_sortie.lua"):
        files[name] = (package.LAB / name).read_bytes()
    meta = dict(format=1, mod=NAME, version="0.9.0", mode="manual-field-test", npc_cap=2,
                files={k: package.digest(v) for k, v in files.items()})
    files["manifest.json"] = json.dumps(meta, indent=2).encode()
    return files


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("action", choices=["build", "stage", "deploy", "rollback"])
    cli.add_argument("directory", type=Path)
    args = cli.parse_args()
    files = payload()
    if args.action == "build":
        out = package.staging_directory(args.directory)
        out.mkdir(parents=True, exist_ok=True)
        archive = out / (NAME + "-0.9.0.zip")
        with zipfile.ZipFile(archive, "w") as z:
            for name, data in files.items():
                z.writestr(zipfile.ZipInfo(NAME + "/" + name), data, zipfile.ZIP_DEFLATED)
        with zipfile.ZipFile(archive) as z:
            assert all(z.read(NAME + "/" + k) == v for k, v in files.items())
        print(archive, package.digest(archive.read_bytes()))
        return
    if args.action == "stage":
        parent = package.staging_directory(args.directory)
        parent.mkdir(parents=True, exist_ok=True)
    else:
        parent = package.installed_mods(args.directory)
    target = parent / NAME
    if args.action == "rollback":
        if target != target.resolve(strict=True) or any(
            (target/k).resolve() != target/k or (target/k).read_bytes() != v for k, v in files.items()
        ):
            raise ValueError("Pilot files differ from current source")
        backup = package.ROOT / ".local" / "backups" / (NAME + "-" + str(time.time_ns()))
        backup.parent.mkdir(parents=True, exist_ok=True)
        target.rename(backup)
        print(backup)
    else:
        package.publish(files, parent, NAME)


if __name__ == "__main__":
    main()
