"""Exercise the shipped archive without installing test code in the game."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import zipfile

from run_network_smoke import port, ROOT

parser = argparse.ArgumentParser()
parser.add_argument("--godot", default="Godot_v4.7.2-stable_win64_console.exe")
parser.add_argument("--soak", action="store_true")
parser.add_argument("--capacity", action="store_true")
parser.add_argument("--pair", action="store_true", help="Requires the M2 package for the migration check")
parser.add_argument("--legacy", action="store_true", help="Also migrate v1 and v2 from M0 and M1 packages")
args = parser.parse_args()
archive = ROOT / "dist/SiliconFactory_v0.1.0_Windows_x64.zip"
logs = ROOT / "logs"
logs.mkdir(exist_ok=True)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def pair(work, pack, fixture):
    script = work / "pair.gd"
    template = (ROOT / "tools/m3_pair.gd").read_text(encoding="utf-8")
    script.write_text(template.replace("# INSERT_BUILD", fixture[fixture.index("func collect"):fixture.index("func open")]), encoding="utf-8")
    udp = str(port())
    jobs = []
    try:
        for role in ["legacy", "host", "client"]:
            data = work / ("peer" if role == "client" else "owner")
            data.mkdir(exist_ok=True)
            log = logs / f"m3_pack_{role}.log"
            target = ROOT / "dist/SiliconFactory_M2_Windows_x64/SiliconFactory.pck" if role == "legacy" else pack
            display = ["--headless"] if role == "legacy" else ["--resolution", "1280x720", "--max-fps", "60"]
            with log.open("wb") as stream:
                job = subprocess.Popen([args.godot, *display, "--main-pack", str(target), "--script", str(script),
                                        "--", role, udp], cwd=work, stdout=stream, stderr=subprocess.STDOUT,
                                       env=dict(os.environ, APPDATA=str(data)))
            jobs.append((job, role, log))
            if role == "legacy":
                if job.wait(25) or "PASS legacy" not in log.read_text(encoding="utf8"):
                    raise RuntimeError(log.read_text(encoding="utf8"))
                continue
            if role == "host":
                until = time.monotonic() + 22
                while "HOST_READY" not in log.read_text(encoding="utf8", errors="replace"):
                    if time.monotonic() >= until or job.poll() is not None:
                        raise RuntimeError(log.read_text(encoding="utf8"))
                    time.sleep(.05)
        for job, role, log in jobs:
            code = job.wait(48)
            output = log.read_text(encoding="utf8", errors="replace")
            print(output)
            if code or "PASS "+role not in output or "ERROR:" in output or "WARNING:" in output:
                raise RuntimeError(role)
        for role in ["host", "client"]:
            shutil.copyfile(next(work.rglob(role+".png")), logs / ("m3_pack_"+role+".png"))
        print("PASS M2 migration and two M3 windows")
    finally:
        for job, _, _ in jobs:
            if job.poll() is None:
                job.kill()
            job.wait()


with tempfile.TemporaryDirectory(prefix="sf-m3-") as directory:
    work = Path(directory)
    before = digest(archive)
    with zipfile.ZipFile(archive) as z:
        if sorted(z.namelist()) != ["README.txt", "SiliconFactory.exe", "SiliconFactory.pck"] or z.testzip():
            raise SystemExit("FAIL archive")
        z.extractall(work)
    pack = work / "SiliconFactory.pck"
    original = digest(pack)
    print("ZIP", before, "PCK", original, flush=True)
    source = ROOT / "tests/dc_visual.gd"
    command = [args.godot, "--headless", "--max-fps", "60", "--main-pack", str(pack), "--script", str(source)]
    command += ["--quit-after", "42000", "--", "soak"] if args.soak else ["--quit-after", "600"]
    result = subprocess.run(command, cwd=work, timeout=720 if args.soak else 30, env=dict(os.environ, APPDATA=str(work)),
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf8", errors="replace")
    print(result.stdout)
    if result.returncode or "PASS datacenter" not in result.stdout or any(k in result.stdout for k in ("ERROR:", "WARNING:", "FAIL ")):
        raise SystemExit("FAIL M3 pack")
    if args.legacy:
        for i in (1, 2):
            prior = ROOT / f"dist/SiliconFactory_M{i-1}_Windows_x64/SiliconFactory.pck"
            for mode, target in [("make", prior), ("read", pack)]:
                result = subprocess.run([args.godot, "--headless", "--main-pack", str(target), "--script",
                                         str(ROOT / "tools/m3_legacy.gd"), "--quit-after", "150", "--", mode, str(i)],
                                        cwd=work, timeout=30, env=dict(os.environ, APPDATA=str(work)),
                                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf8", errors="replace")
                print(result.stdout)
                if result.returncode or "PASS " not in result.stdout or any(k in result.stdout for k in ("ERROR:", "WARNING:", "FAIL ")):
                    raise SystemExit("FAIL legacy migration")
    if args.capacity:
        base = source.read_text(encoding="utf8")
        extra = (ROOT / "tests/dc_capacity.gd").read_text(encoding="utf8")
        script = work / "capacity.gd"
        script.write_text(base[:base.index("func run()")] + extra[extra.index("func run()"):], encoding="utf8")
        result = subprocess.run([args.godot, "--headless", "--main-pack", str(pack), "--script", str(script),
                                 "--quit-after", "600"], cwd=work, timeout=100, env=dict(os.environ, APPDATA=str(work)),
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf8", errors="replace")
        print(result.stdout)
        if result.returncode or "PASS datacenter" not in result.stdout or any(k in result.stdout for k in ("ERROR:", "WARNING:", "FAIL ")):
            raise SystemExit("FAIL rack capacity")
    if args.pair:
        pair(work, pack, source.read_text(encoding="utf8"))
    if digest(archive) != before or digest(pack) != original:
        raise SystemExit("FAIL artifact changed")
    print("PASS M3 package")
