"""Verify corporate field candidates against local EP1 records and stage an isolated manual CET trial."""
import argparse
import re
import zipfile
from pathlib import Path

import package
from check_b2 import read_ids, tid

NAME = "NightCityCorporatePilot"
PILOT = package.ROOT / "engine" / "corporate"


def audit(game):
    types, fields = read_ids((game / "r6/cache/tweakdb_ep1.bin").read_bytes())
    actor = types[tid("Character.spr_animals_bouncer1_ranged1_omaha_mb")]
    source = (PILOT / "ngd_corp_records.lua").read_text(encoding="utf-8")
    rows = re.findall(r'^row\("(\w+)","(\w+)","(\w+)","(\w+)","(\w+)"\)$', source, re.M)
    required = {(k, r) for k in ("AR", "MT", "KT", "contract") for r in ("guard", "agent")}
    required.update({("contract", "merc"), ("contract", "partner")})
    if len(rows) != len(required) or {(k, r) for k, _, r, _, _ in rows} != required:
        raise ValueError("Incomplete corporate records")
    for company, group, role, rarity, name in rows:
        record = "Character." + name
        if types.get(tid(record)) != actor or not name.startswith(("arasaka_", "militech_", "cpz_kangtao_", "security_", "generic_merc_")):
            raise ValueError("Invalid candidate " + record)
        for key, expected in [("affiliation", "Factions." + group), ("characterType", "NPCType.Human"),
                              ("rarity", "NPCRarity." + rarity)]:
            if fields.get(tid(record + "." + key)) != tid(expected):
                raise ValueError(record + "." + key)
        for key in ("primaryEquipment", "archetypeData"):
            if fields.get(tid(record + "." + key)) not in types:
                raise ValueError(record + "." + key)
        print("OK", company, role, record)
    print("PASS", len(rows), "records (static checks only)")


def build(output):
    target = package.staging_directory(output)
    target.mkdir(parents=True, exist_ok=True)
    files = [PILOT / name for name in ("init.lua", "ngd_corp_records.lua", "ngd_corp_pilot.lua")]
    files += [PILOT.parent / "pilot" / name for name in ("ngd_pilot.lua", "ngd_codeware.lua")]
    files += [package.LAB / name for name in ("ngd_corp_registry.lua", "ngd_corporate.lua")]
    payload = {NAME + "/" + f.name: f.read_bytes() for f in files}
    path = target / (NAME + "-manual.zip")
    with zipfile.ZipFile(path, "w") as z:
        for name, data in sorted(payload.items()):
            z.writestr(zipfile.ZipInfo(name), data, zipfile.ZIP_DEFLATED)
    with zipfile.ZipFile(path) as z:
        if {key: z.read(key) for key in z.namelist()} != payload:
            raise ValueError("Pilot verification failed")
    print(path, package.digest(path.read_bytes()))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("game", type=Path)
    cli.add_argument("--build", type=Path)
    args = cli.parse_args()
    audit(args.game)
    if args.build:
        build(args.build)
