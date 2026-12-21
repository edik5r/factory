"""Windowed loopback acceptance with independent user data."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from run_network_smoke import port, ROOT

with tempfile.TemporaryDirectory(prefix="sf-view-") as tmp:
    jobs = []
    files = []
    udp = str(port())
    try:
        for role in ["host", "client"]:
            folder = Path(tmp)/role
            folder.mkdir()
            log = open(folder/"visual.log", "w+", encoding="utf8", errors="replace")
            files.append(log)
            jobs.append(subprocess.Popen([sys.argv[1],"--max-fps","60","--resolution","1280x720",
                "-s","res://tests/window_pair.gd","--",role,udp],cwd=ROOT,
                env=dict(os.environ, APPDATA=str(folder)),stdout=log,stderr=subprocess.STDOUT))
            if role=="host":
                import time
                end = time.monotonic()+15
                while time.monotonic()<end and jobs[0].poll() is None:
                    if "HOST_READY" in (folder/"visual.log").read_text(errors="replace"):
                        break
                    time.sleep(.05)
        for job, log in zip(jobs, files):
            code = job.wait(35)
            log.seek(0)
            output = log.read()
            print(output)
            if code or "PASS window" not in output or "ERROR" in output or "WARNING" in output:
                sys.exit(1)
    finally:
        for job in jobs:
            if job.poll() is None:
                job.kill()
            job.wait()
        for log in files:
            log.close()

