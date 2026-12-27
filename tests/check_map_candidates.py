from pathlib import Path
import csv
from collections import Counter
p=Path(__file__).resolve().parents[1]/"map_audit_candidates.csv"
with p.open(encoding="utf-8-sig",newline="") as f: rows=list(csv.DictReader(f))
assert len(rows)==50
assert [r["audit_id"] for r in rows]==[f"NC{i:03}" for i in range(1,51)]
assert len({r["candidate_anchor"] for r in rows})==50
assert {v for r in rows for v in r["presence_ids"].split(";") if v} == {"ML","TC","VA","6S","AN","VB","MX","SC","WR","AL","BG"}
for r in rows:
 assert r["status"]=="research_only" and r["owner_status"]=="unknown"
 assert not r["actual_owner_id"] and not r["geometry_ref"] and not r["game_anchor_id"]
 assert r["free_for_recovery"]==r["spawn_verified"]=="false"
 assert r["evidence_assessment_ru"] and r["field_checks_ru"] and r["evidence_refs"].startswith("https://")
print("MAP CANDIDATES PASS: 50 distinct research rows, 11 faction references, 0 verified owners/geometries, 0 spawn/recovery permissions")
print(dict(Counter(r["classification"] for r in rows)))
