"""Validation of design input only; no Godot gameplay is implemented here."""
from pathlib import Path
import collections
import json
import math
import re

def check(condition, message):
    if not condition:
        raise ValueError(message)

p = Path(__file__).with_name("catalog_seed.json")
d = json.loads(p.read_text(encoding="utf-8"))
idx = {x["id"]: x for x in d["items"]}
check(len(idx) == len(d["items"]), "duplicate item IDs")
for x in idx.values():
    check(bool(re.fullmatch(r"[a-z][a-z0-9_]*", x["id"])), f"bad id {x['id']}")
    check(1 <= x["tier"] <= 5 and 1 <= x["stack_limit"] <= 99, x["id"])
    check(type(x["buy_cents"]) is int and x["buy_cents"] >= 0, x["id"])
    check(set(("name_ru", "name_en", "stats")) <= set(x), x["id"])
check(len({r["id"] for r in d["recipes"]}) == len(d["recipes"]), "duplicate recipe")
for r in d["recipes"]:
    m = idx[r["machine_id"]]
    check(m["kind"] == "machine" and m["tier"] <= r["tier"], r["id"])
    check(0 < r["power_w"] <= m["stats"]["peak_w"] and r["duration_s"] > 0, r["id"])
    for entries in (r["inputs"], r["outputs"]):
        check(bool(entries), r["id"])
        for id, units in entries.items():
            check(id in idx and idx[id]["tier"] <= r["tier"], f"{r['id']} bad reference {id}")
            check(type(units) is int and units > 0, r["id"])
check(len({k for r in d["recipes"] if r["tier"] <= 2 for k in r["outputs"]}) >= 5, "T3 locked")
for deposit in d["deposits"]:
    check(deposit["resource_id"] in idx and deposit["reserve_units"] > 0, deposit["id"])

cash = d["game_constants"]["starting_cash_cents"]
for c in d["pc_contracts"]:
    ids = c["reference_build"]
    parts = collections.defaultdict(list)
    for id in ids:
        x = idx[id]
        check(x["tier"] <= c["tier"], f"{c['id']} unavailable part")
        parts[x["kind"]].append(x["stats"])
    for k in ["case", "motherboard", "cpu", "cooler", "psu"]:
        check(len(parts[k]) == 1, f"{c['id']} bad {k} count")
    case, board, cpu, cooler, psu = [parts[k][0] for k in ["case", "motherboard", "cpu", "cooler", "psu"]]
    ram, gpus, storage = parts["ram"], parts["gpu"], parts["storage"]
    check(board["socket"] == cpu["socket"] and cpu["socket"] in cooler["sockets"], c["id"]+" socket")
    check(board["form_factor"] in case["form_factors"] and psu["form_factor"] in case["psu_form_factors"], c["id"]+" form factor")
    check(cooler["cooler_type"] in case["cooler_types"] and cooler["removal_cap_w"] >= cpu["peak_w"], c["id"]+" cooling")
    check(0 < len(ram) <= board["ram_slots"] and all(r["generation"] == board["ram_generation"] for r in ram), c["id"]+" RAM")
    ram_gb = sum(r["capacity_gb"] for r in ram)
    check(ram_gb <= board["max_memory_gb"], c["id"]+" maximum RAM")
    check(sum(g["slots"] for g in gpus) <= board["gpu_slots"] and all(g["length_mm"] <= case["gpu_clearance_mm"] for g in gpus), c["id"]+" GPU")
    check(0 < len(storage) <= min(board["storage_ports"],case["storage_bays"]), c["id"]+" storage")
    peak = sum(s.get("peak_w",0) for k,v in parts.items() if k != "psu" for s in v)
    check(psu["rated_w"] >= d["game_constants"]["psu_headroom_factor"]*peak, c["id"]+" PSU")
    cpu_score=cpu["cores"]*cpu["ghz"]*cpu["ipc"]*(1+0.15*max(0,cpu["threads"]/cpu["cores"]-1))
    req = c["requirements"]
    check(cpu_score >= req["cpu_score_min"] and ram_gb >= req["ram_gb_min"], c["id"]+" CPU/RAM req")
    check(sum(s["capacity_gb"] for s in storage) >= req["storage_gb_min"], c["id"]+" storage req")
    check(sum(g["gpu_score"] for g in gpus) >= req["gpu_score_min"], c["id"]+" GPU req")
    check(not req["requires_display"] or cpu["igpu"] or gpus, c["id"]+" display req")
    cost=sum(idx[i]["buy_cents"] for i in ids)
    check(cash >= cost and c["reward_cents"] > cost, c["id"]+" economy")
    cash+=c["reward_cents"]-cost
    if c["id"]=="c_office_basic":
        check((cost,c["reward_cents"],cash)==(45500,58500,163000),"starter BOM mismatch")
    print(f"PASS {c['id']}: BOM {cost}c, payout {c['reward_cents']}c, CPU {cpu_score:.3f}, peak {peak}W, resulting cash {cash}c")
rp=sum(c["first_rp"] for c in d["pc_contracts"])
check(rp==5,"T2 RP")
a=d["unique_rp_awards"]
rp+=a["first_server"]+a["first_network"]+a["five_t2_products"]
check(rp>=20,"T3 RP")
rp+=a["four_servers_sla_1800s"]
check(rp>=60,"T4 RP")
rp+=a["stable_automation"]+a["advanced_contract"]
check(rp>=150,"T5 RP")
print(f"PASS data references, unique IDs, 5+ T2 products and RP gates; {len(idx)} items, {len(d['recipes'])} recipes, {len(d['workloads'])} workloads")
print("This is an offline data check, not a game test.")
