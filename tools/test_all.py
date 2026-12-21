import argparse
import datetime
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--godot", default="godot")
args = parser.parse_args()
out = ROOT / "logs/test_runs" / datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
out.mkdir(parents=True)
print("Logs", out, flush=True)


def check(name, command, expected, limit=60):
    with tempfile.TemporaryDirectory(prefix="sf-test-") as tmp:
        env = dict(os.environ, PYTHONUTF8="1")
        if name != "import":
            env["APPDATA"] = tmp
        proc = subprocess.run(command, cwd=ROOT, timeout=limit, env=env, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, encoding="utf8", errors="replace")
        (out / (name+".log")).write_text(proc.stdout, encoding="utf8")
        if proc.returncode or re.search("ERROR:|Parse Error|WARNING:|FAIL ", proc.stdout) or not re.search(expected, proc.stdout):
            print(proc.stdout)
            sys.exit(1)
        print("PASS", name, proc.stdout.strip().splitlines()[-1], flush=True)


godot = [args.godot, "--headless", "--path", "."]
check("import", godot+["--editor","--import","--quit"], "Godot Engine")
check("unit", godot+["-s","res://tests/run_tests.gd"], r"PASS [1-9]\d* checks, 0 failures")
check("ui", godot+["-s","res://tests/visual.gd"], "PASS visual")
check("workshop", godot+["-s","res://tests/workshop_visual.gd"], "PASS workshop")
check("pc", godot+["-s","res://tests/pc_visual.gd"], "PASS workshop")
check("datacenter", godot+["-s","res://tests/dc_visual.gd"], "PASS datacenter")
check("network", [sys.executable,"tools/run_network_smoke.py","--godot",args.godot], "PASS ENet", 110)
