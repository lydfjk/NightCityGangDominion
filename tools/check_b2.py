"""Read-only B2 record audit for a local Phantom Liberty TweakDB (format 8).
See WolvenKit.RED4/TweakDB/TweakDBReader.cs for the table layout.
"""
import argparse
import re
import struct
import zlib
from pathlib import Path

from package import LAB


def tid(name):
    data = name.encode("ascii")
    return zlib.crc32(data) | (len(data) << 32)


def read_ids(data):
    # TweakDBID column. Only this column is needed for the four references.
    tag = 14695981039346656037
    for v in b"TweakDBID":
        tag = ((tag ^ v) * 1099511628211) % (1 << 64)
    magic, version, _, _, start, records, end = struct.unpack_from("<7I", data)
    if magic != 0x0BB1DB47 or version != 8:
        raise ValueError("Unsupported TweakDB")
    count, = struct.unpack_from("<I", data, records)
    if end - records != count * 12 + 4:
        raise ValueError("Record section length")
    types = dict(struct.iter_unpack("<QI", data[records + 4:end]))
    columns, = struct.unpack_from("<I", data, start)
    for i in range(columns):
        key, n, m, pos = struct.unpack_from("<QIII", data, start + 4 + i * 20)
        if key != tag:
            continue
        if struct.unpack_from("<I", data, pos)[0] != n:
            raise ValueError("Reference count")
        values = struct.unpack_from(f"<{n}Q", data, pos + 4)
        pos += 4 + n * 8
        if struct.unpack_from("<I", data, pos)[0] != m:
            raise ValueError("Flat count")
        keys = struct.iter_unpack("<QI", data[pos + 4:pos + 4 + m * 12])
        return types, {name: values[index] for name, index in keys}
    raise ValueError("TweakDBID references not found")


def audit(cache):
    types, fields = read_ids(cache.read_bytes())
    actor = types[tid("Character.spr_animals_bouncer1_ranged1_omaha_mb")]
    source = (LAB / "ngd_records.lua").read_text(encoding="utf-8")
    rows = re.findall(r'^row\("(\w+)","(\w+)","(\w+)","(\w+)","(\w+)"\)$', source, re.M)
    if len(rows) != source.count('\nrow(') or len({r[0] for r in rows}) != 11:
        raise ValueError("Incomplete catalog")
    for faction, group, role, rarity, name in rows:
        record = "Character." + name
        if types.get(tid(record)) != actor:
            raise ValueError(record + " record type")
        for field, expected in [("affiliation", "Factions." + group), ("characterType", "NPCType.Human"),
                                ("rarity", "NPCRarity." + rarity)]:
            if fields.get(tid(record + "." + field)) != tid(expected):
                raise ValueError(record + "." + field)
        for field in ["archetypeData", "primaryEquipment"]:
            if fields.get(tid(record + "." + field)) not in types:
                raise ValueError(record + "." + field)
        print(f"OK {faction} {role} {rarity} {record}")
    print(f"PASS {len(rows)} references / 11 factions. No game session, no spawn test.")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("game_root", type=Path)
    audit(cli.parse_args().game_root / "r6/cache/tweakdb_ep1.bin")
