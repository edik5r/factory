import argparse
import json
import os
from pathlib import Path
import queue
import socket
import subprocess
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]


def port():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class Probe:
    def __init__(self, group, role, scenario="basic"):
        self.role = role
        self.scenario = scenario
        self.q = queue.Queue()
        self.events = []
        self.errors = []
        self.base = group.base
        self.until = time.monotonic() + 45
        self.stop_file = self.base / (role + ".stop")
        self.stop_file.unlink(missing_ok=True)
        args = [group.godot, "--headless", "--log-file", str(self.base / f"{len(group.jobs)}.log"),
                "-s", "res://tests/net_probe.gd", "--", "--role", role, "--port", str(group.port),
                "--scenario", scenario, "--run-id", self.base.as_posix()]
        self.proc = subprocess.Popen(args, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                     encoding="utf8", errors="replace", env=dict(os.environ, APPDATA=str(self.base)))
        group.jobs.append(self)
        self.thread = threading.Thread(target=self.read, daemon=True)
        self.thread.start()

    def read(self):
        for line in self.proc.stdout:
            if "SF_EVENT " in line:
                item = json.loads(line.split("SF_EVENT ", 1)[1])
                print(self.role, item, flush=True)
                self.q.put(item)
            elif "ERROR" in line or "WARNING" in line:
                if self.scenario == "bind" and line.strip() == "ERROR: Couldn't create an ENet host.":
                    print("EXPECTED bind refusal")
                    continue
                self.errors.append(line.strip())
                print(line, flush=True)
        self.q.put(None)

    def wait(self, name, **wanted):
        end = min(self.until, time.monotonic()+18)
        while True:
            try:
                item = self.q.get(timeout=max(0, end-time.monotonic()))
            except queue.Empty:
                raise RuntimeError((self.role, name, wanted, self.events, self.errors))
            if item is None:
                raise RuntimeError(("premature exit", self.role, self.events, self.errors))
            self.events.append(item)
            if item["event"] == name and wanted.items() <= item.items():
                return item

    def stop(self):
        self.stop_file.touch()
        if self.proc.wait(timeout=5):
            raise RuntimeError(self.errors)
        self.thread.join(2)
        if self.errors:
            raise RuntimeError(self.errors)


class Group:
    def __init__(self, godot, base):
        self.godot = godot
        self.base = Path(base)
        self.port = port()
        self.jobs = []

    def clean(self):
        for job in self.jobs:
            if job.proc.poll() is None:
                job.proc.kill()
            job.proc.wait(timeout=5)
            job.thread.join(2)
            job.proc.stdout.close()


def scenario(g):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as busy:
        busy.bind(("127.0.0.1", g.port))
        conflict = Probe(g, "host", "bind")
        conflict.wait("failed", reason="BIND")
        conflict.proc.wait(3)
    for attempt in range(3):
        h = Probe(g, "host")
        try:
            h.wait("ready")
            break
        except RuntimeError:
            if attempt == 2 or {"event":"failed","reason":"BIND"} not in h.events:
                raise
            g.port = port()
    silent = Probe(g, "client", "silent")
    silent.wait("expired")
    silent.stop()
    bad = Probe(g, "client", "wrong")
    bad.wait("failed", reason="VERSION_MISMATCH")
    bad.stop()
    c = Probe(g, "client")
    c.wait("connected", rev=0, value=False)
    c.wait("command_result", code="OUT_OF_RANGE", rev=0)
    c.wait("command_result", code="OK", rev=1, value=True)
    c.wait("snapshot", rev=1, value=True)
    h.wait("snapshot", rev=1, value=True)
    c.wait("command_result", code="OK", rev=1, value=True)
    c.wait("command_result", code="OK", rev=2)
    c.wait("command_result", code="INVALID", rev=2)
    h.wait("snapshot", rev=2, value=True)
    extra = Probe(g, "client", "extra")
    extra.wait("failed")
    extra.proc.wait(3)
    g.aborted = c
    c.proc.kill()
    c.proc.wait(3)
    h.wait("disconnected", lease="", rev=3)
    absent = Probe(g, "client", "absent")
    absent.wait("failed", reason="UNAUTHORIZED")
    absent.stop()
    again = Probe(g, "client", "reconnect")
    again.wait("connected", id="p2", value=True, rev=3)
    again.wait("command_result", code="UNAUTHORIZED", rev=3)
    again.wait("failed", reason="INVALID")
    again.stop()
    h.wait("disconnected", rev=3)
    h.stop()
    tick = h.wait("saved")["tick"]
    restored = Probe(g, "host", "restore")
    restored.wait("ready", tick=tick)
    peer = Probe(g, "client", "restore")
    peer.wait("connected", rev=3, id="p2", value=True)
    peer.wait("command_result",code="OK",rev=4)
    peer.wait("command_result",code="OK",rev=4)
    peer.wait("command_result",code="OK",rev=5)
    peer.wait("command_result",code="OK",rev=6)
    peer.wait("built",cash=132000,private=True,yaw=90)
    restored.wait("built",cash=132000,private=True,yaw=90)
    restored.stop()
    peer.wait("failed", reason="DISCONNECTED")
    peer.stop()
    warehouse = Probe(g, "host", "warehouse")
    warehouse.wait("ready")
    returning = Probe(g, "client", "warehouse")
    returning.wait("warehouse", cash=132000,private=True,rack=True)
    returning.wait("command_result",code="OCCUPIED",rev=8)
    returning.wait("retained",uid="e2")
    returning.stop()
    warehouse.wait("disconnected",rev=8)
    warehouse.stop()
    clinic = Probe(g, "host", "clinic")
    clinic.wait("ready")
    tech = Probe(g, "client", "clinic")
    clinic.wait("testing", parts=7, owner="p2")
    clinic.wait("command_result", code="BUSY")
    tech.wait("paid", cash=130500, rp=0)
    clinic.wait("paid", cash=130500, rp=0)
    tech.stop()
    clinic.wait("disconnected", rev=16)
    clinic.stop()
    dc = Probe(g, "host", "dc")
    dc.wait("ready")
    tenant = Probe(g, "client", "dc")
    fee = tenant.wait("rent", mbps=100, rate=10)
    dc.wait("rent", cash=fee["cash"], earned=fee["earned"], mbps=100, rate=10)
    cut = tenant.wait("cut", rate=0)
    dc.wait("cut", rate=0, earned=cut["earned"])
    tenant.stop()
    dc.stop()


def run(godot):
    with tempfile.TemporaryDirectory(prefix="sf-m3-") as base:
        g = Group(godot, base)
        try:
            scenario(g)
            for job in g.jobs:
                job.thread.join(2)
                if job.errors or (job.proc.returncode and job is not g.aborted):
                    raise RuntimeError((job.role,job.errors,job.proc.returncode))
        finally:
            g.clean()
    print("PASS ENet")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default="godot")
    run(parser.parse_args().godot)
