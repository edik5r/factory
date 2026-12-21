"""Run the M2 acceptance cycle against a freshly unpacked, test-free PCK."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--godot", default="godot")
args = parser.parse_args()
archive = root / "dist/SiliconFactory_M2_Windows_x64.zip"
with tempfile.TemporaryDirectory(prefix="sf-m2-pack-") as directory:
    work = Path(directory)
    with zipfile.ZipFile(archive) as z:
        if sorted(z.namelist()) != ["README.txt", "SiliconFactory.exe", "SiliconFactory.pck"] or z.testzip():
            raise SystemExit("FAIL archive")
        z.extractall(work)
    # The exported pack deliberately excludes tests. Inline the external harness.
    base = (root / "tests/workshop_visual.gd").read_text(encoding="utf-8")
    cycle = (root / "tests/pc_visual.gd").read_text(encoding="utf-8")
    source = base[:base.index("func capture")] + cycle[cycle.index("func shot"):] + "\n" + base[base.index("func cleanup"):]
    probe = work / "probe.gd"
    probe.write_text(source, encoding="utf-8")
    result = subprocess.run([args.godot, "--headless", "--main-pack", str(work / "SiliconFactory.pck"),
                             "--script", str(probe), "--quit-after", "600"], cwd=work, timeout=30,
                            env=dict(os.environ, APPDATA=str(work)), stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, encoding="utf8", errors="replace")
    print(result.stdout)
    if result.returncode or "PASS workshop" not in result.stdout or any(k in result.stdout for k in ("ERROR:", "WARNING:", "FAIL ")):
        raise SystemExit("FAIL exported PC cycle")
    print("PASS M2 ZIP + PCK")
