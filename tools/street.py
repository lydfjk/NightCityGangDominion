"""Build the district CET package outside the game. QA and normal archives are distinct."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile
import package
import check_b2

ROOT = package.ROOT
MOD = "NightCityGangDominion"
CET = package.MODS_DIR / MOD
RED = Path("r6/scripts") / MOD
STREET = ROOT / "engine/street"


def payload(trial):
    sources = [package.LAB / name for name in package.CORE_FILES]
    sources += [STREET / "init.lua", STREET / "ngd_district.lua",
                STREET / "ngd_checkpoint.lua", package.LAB / "ngd_persistence.lua",
                ROOT / "engine/corp_live/ngd_live_world.lua", ROOT / "engine/pilot/ngd_codeware.lua",
                ROOT / "engine/corporate/ngd_corp_records.lua"]
    if trial:
        sources += [ROOT / "tools/street_trial.lua"]
    files = {CET / f.name: f.read_bytes() for f in sources}
    if len(files) != len(sources):
        raise ValueError("CET path collision")
    if trial:
        files[RED / "NGDTrial.reds"] = (ROOT / "tools/NGDTrial.reds").read_bytes()
        hook = b'trial=require("street_trial").new(controller,{Game=Game,EulerAngles=EulerAngles,Vector4=Vector4},log)'
        trace = b'local f=io.open("trial.txt","a");if f then f:write(msg,"\\n");f:close() end'
        entry = files[CET / "init.lua"]
        if any(entry.count(tag) != 1 for tag in (b"-- TEST_HOOK", b"-- TEST_TRACE", b"-- TEST_PANEL")):
            raise ValueError("QA hooks unavailable")
        entry = entry.replace(b"-- TEST_HOOK", hook).replace(b"-- TEST_TRACE", trace)
        files[CET / "init.lua"] = entry.replace(b"-- TEST_PANEL", b"trial:panel(c,checkpoint,ImGui)")
    for f in [ROOT / "engine/corp_live/NGDCorpGate.reds", STREET / "NGDGang.reds"]:
        files[RED / f.name] = f.read_bytes()
    for path, data in files.items():
        if path.suffix == ".lua":
            for dep in re.findall(rb'require\(["\']([a-zA-Z_0-9]+)["\']\)', data):
                if CET / (dep.decode() + ".lua") not in files:
                    raise ValueError("Missing dependency " + dep.decode())
    spec = dict(version="0.15.0", mod=MOD, trial=trial, game="2.51", schema=15,
                conflicts=[MOD, "NightCityCorporateWar", "NightCityGangDominionPilot", "NightCityCorporatePilot"],
                files={p.as_posix(): package.digest(v) for p, v in sorted(files.items())})
    files[CET / "manifest.json"] = json.dumps(spec, indent=2).encode()
    return files


def build(game, output, trial=False):
    files = payload(trial)
    output = package.staging_directory(output)
    output.mkdir(parents=True, exist_ok=True)
    for dep in ["bin/x64/Cyberpunk2077.exe", "bin/x64/plugins/cyber_engine_tweaks.asi",
                "red4ext/plugins/Codeware/Codeware.dll", "engine/tools/scc.exe"]:
        if not (game / dep).is_file():
            raise ValueError("Missing " + dep)
    check_b2.audit(game / "r6/cache/tweakdb_ep1.bin")
    with tempfile.TemporaryDirectory(dir=output) as d:
        folder = Path(d)
        for path, data in files.items():
            (folder / path).parent.mkdir(exist_ok=True, parents=True)
            (folder / path).write_bytes(data)
        compiler = ROOT / ".local/framework-candidates/redscript-cli.exe"
        argv = [compiler, "compile", "-s", folder / RED, "-s", game / "red4ext/plugins/Codeware/Scripts"]
        for path in (game / "r6/scripts").iterdir():
            if path.name not in (MOD, "NightCityCorporateWar") and (path.is_dir() or path.suffix == ".reds"):
                argv += ["-s", path]
        subprocess.run([*argv, "-b", game / "r6/cache/final.redscripts", "-o", folder / "check.redscripts"], check=True)
        if not (folder / "check.redscripts").stat().st_size:
            raise ValueError("Empty redscript output")
        lua = ROOT / ".local/lua54/lua54.exe"
        check = 'for name in io.lines() do assert(loadfile(name)) end'
        subprocess.run([lua, "-e", check], cwd=folder / CET, check=True, text=True,
                       input="".join(p.name+"\n" for p in files if p.suffix == ".lua"))
        name = MOD + "-0.15.0-" + ("QA" if trial else "street") + ".zip"
        archive = folder / name
        with zipfile.ZipFile(archive, "w") as z:
            for path, data in sorted(files.items()):
                z.writestr(zipfile.ZipInfo(path.as_posix()), data, zipfile.ZIP_DEFLATED)
        with zipfile.ZipFile(archive) as z:
            if len(z.namelist()) != len(files) or {Path(p): z.read(p) for p in z.namelist()} != files:
                raise ValueError("Archive mismatch")
        target = output / name
        if target.exists() and target.read_bytes() != archive.read_bytes():
            raise FileExistsError("Use a new staging folder for this revision")
        if not target.exists():
            archive.rename(target)
        print(target, len(files), package.digest(target.read_bytes()))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game", type=Path)
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    parser.add_argument("--trial", action="store_true")
    args = parser.parse_args()
    build(args.game.resolve(strict=True), args.output, args.trial)
