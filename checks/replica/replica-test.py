# SPDX-License-Identifier: MIT OR Apache-2.0
# The replica tool (packages/nixvm-replica) against TWO simulated pools, the update host's and the replica's: `zfs` on PATH is a stub (datasets with a
# content marker, snapshots with guid, createtxg and user properties, send/receive as JSON streams with OpenZFS's rule that an incremental receive without
# -F needs the target's newest snapshot to be the stream's source and the head unchanged since), and `ssh` is a stub that runs the command against the
# source's pool. Run by the flake check `replica-tool`:
#   python3 replica-test.py <path of the nixvm-replica binary>
import json
import os
import subprocess
import sys
import tempfile

TOOL = sys.argv[1]
fail = 0


def check(cond, what):
    global fail
    if not cond:
        print(f"FAIL: {what}")
        fail = 1


STUB = r'''#!/usr/bin/env python3
import json, os, sys
st = os.environ["ZSTATE"]
m = json.load(open(st))
ds, log = m["ds"], m["log"]
a = [x for x in sys.argv[1:] if x not in ("-H", "-p")]
def save():
    with open(st + ".tmp", "w") as f:
        json.dump(m, f)
    os.replace(st + ".tmp", st)
def die(msg):
    print(msg, file=sys.stderr); sys.exit(1)
def split(n):
    d, _, s = n.partition("@")
    return d, s
def snap(n):
    d, s = split(n)
    for x in ds.get(d, {}).get("snaps", []):
        if x["n"] == s:
            return x
    return None
log.append(" ".join(sys.argv[1:])); save()
v = a[0]
if v == "list":
    tgt = a[-1]
    if "-t" in a:
        d = ds.get(tgt)
        if d is None: die("no dataset")
        cols = a[a.index("-o") + 1].split(",")
        for x in sorted(d["snaps"], key=lambda x: x["txg"]):
            print("\t".join({"name": f"{tgt}@{x['n']}", "createtxg": str(x["txg"]), "nixvm:accepted": x.get("props", {}).get("nixvm:accepted", "-")}[c] for c in cols))
        sys.exit(0)
    ok = snap(tgt) is not None if "@" in tgt else tgt in ds
    if ok: print(tgt)
    sys.exit(0 if ok else 1)
if v == "get":
    tgt, prop = a[-1], a[-2]
    if "@" in tgt:
        x = snap(tgt)
        if x is None: die("no snapshot")
        print({"guid": x["guid"]}.get(prop, x.get("props", {}).get(prop, "-"))); sys.exit(0)
    d = ds.get(tgt)
    if d is None: die("no dataset")
    if prop.startswith("written@"):
        x = snap(tgt + "@" + prop.split("@", 1)[1])
        if x is None: die("no snapshot")
        print("0" if d["content"] == x["content"] else "4096"); sys.exit(0)
    print({"readonly": d.get("ro", "off")}[prop]); sys.exit(0)
if v == "set":
    k, val = a[1].split("=", 1)
    if "@" in a[2]:
        x = snap(a[2])
        if x is None: die("no snapshot")
        x.setdefault("props", {})[k] = val
    else:
        if k != "readonly": die("stub: only readonly on a dataset")
        ds[a[2]]["ro"] = val
    save(); sys.exit(0)
if v == "send":
    to = snap(a[-1])
    if to is None: die("no snapshot")
    frm = None
    if "-i" in a:
        frm = snap(a[a.index("-i") + 1])
        if frm is None: die("no incremental source")
    json.dump({"from": None if frm is None else {"n": frm["n"], "guid": frm["guid"]}, "to": {"n": to["n"], "guid": to["guid"], "content": to["content"]}}, sys.stdout)
    sys.exit(0)
if v == "receive":
    if "-F" in a: die("the tool must never receive with -F")
    tgt = a[-1]; s = json.load(sys.stdin)
    if s["from"] is None:
        if tgt in ds: die("destination exists")
        m["txg"] += 1
        ds[tgt] = {"content": s["to"]["content"], "snaps": [{"n": s["to"]["n"], "guid": s["to"]["guid"], "content": s["to"]["content"], "txg": m["txg"]}]}
    else:
        d = ds.get(tgt)
        if d is None: die("destination does not exist")
        newest = max(d["snaps"], key=lambda x: x["txg"])
        if newest["n"] != s["from"]["n"] or newest["guid"] != s["from"]["guid"]: die("most recent snapshot does not match incremental source")
        if d["content"] != newest["content"]: die("destination has been modified since most recent snapshot")
        m["txg"] += 1
        d["snaps"].append({"n": s["to"]["n"], "guid": s["to"]["guid"], "content": s["to"]["content"], "txg": m["txg"]})
        d["content"] = s["to"]["content"]
    save(); sys.exit(0)
die("stub: unknown " + " ".join(sys.argv[1:]))
'''
SSH = '''#!/bin/sh
# ssh -o BatchMode=yes HOST CMD...: the command runs against the source's pool
shift 3
ZSTATE="$ZREMOTE" exec "$@"
'''

G = "p/vm/golden/win"


def snapv(n, txg, content, acc=False):
    x = {"n": n, "txg": txg, "content": content, "guid": f"g-{n}"}
    if acc:
        x["props"] = {"nixvm:accepted": "on"}
    return x


def source():
    return {"txg": 40, "log": [], "ds": {G: {"ro": "on", "content": "d11", "snaps": [
        snapv("v4", 4, "v4", True), snapv("v5", 5, "v5", True),
        snapv("2030-12-08-170017", 8, "v5"),  # a backup snapshot: never travels
        snapv("2030-12-10", 10, "d10", True),
        snapv("2030-12-11", 11, "d11"),  # not accepted yet: never travels
    ]}}}


def replica():
    return {"txg": 20, "log": [], "ds": {G: {"ro": "on", "content": "v5", "snaps": [snapv("v4", 4, "v4"), snapv("v5", 5, "v5")]}}}


tmp = tempfile.mkdtemp()
bindir = os.path.join(tmp, "bin")
os.makedirs(bindir)
for name, text in (("zfs", STUB.replace("#!/usr/bin/env python3", "#!" + sys.executable, 1)), ("ssh", SSH)):
    with open(os.path.join(bindir, name), "w") as f:
        f.write(text)
    os.chmod(os.path.join(bindir, name), 0o755)
local_path = os.path.join(tmp, "local.json")
remote_path = os.path.join(tmp, "remote.json")
pub = os.path.join(tmp, "publish")


def run(loc, rem, *args):
    for p, s in ((local_path, loc), (remote_path, rem)):
        with open(p, "w") as f:
            json.dump(s, f)
    env = {**os.environ, "PATH": f"{bindir}:{os.environ['PATH']}", "ZSTATE": local_path, "ZREMOTE": remote_path}
    p = subprocess.run([TOOL, *args, "--publish", pub], capture_output=True, text=True, env=env, timeout=60)
    with open(local_path) as f:
        loc = json.load(f)
    with open(remote_path) as f:
        rem = json.load(f)
    return p, loc, rem


def names(m):
    return [x["n"] for x in sorted(m["ds"][G]["snaps"], key=lambda x: x["txg"])]


def accepted(m):
    return [x["n"] for x in sorted(m["ds"][G]["snaps"], key=lambda x: x["txg"]) if x.get("props", {}).get("nixvm:accepted") == "on"]


pull = ["pull", "--from", "big", "--golden", G]

# 1. the replica stopped at v5: it receives the accepted versions after it, only those, and accepts them (and v5, which the source accepted)
p, loc, rem = run(replica(), source(), *pull)
check(p.returncode == 0, f"pull: {p.stderr}")
check(names(loc) == ["v4", "v5", "2030-12-10"], f"pull: only accepted versions arrive, the backup snapshot and the unaccepted version do not ({names(loc)})")
check(accepted(loc) == ["v5", "2030-12-10"], f"pull: received versions are accepted here, and the base too ({accepted(loc)})")
check(loc["ds"][G]["content"] == "d10" and loc["ds"][G]["ro"] == "on", "pull: the replica holds the current version, readonly")
check(any("send -i p/vm/golden/win@v5 p/vm/golden/win@2030-12-10" in l for l in rem["log"]), "pull: an incremental stream from the replica's newest version")
check(open(os.path.join(pub, "p_vm_golden_win")).read().strip() == f"{G}@2030-12-10", "pull: the local acceptance event")
check(not any("-F" in l.split() for l in loc["log"]), "pull: never -F")
# 2. again: nothing to receive
p, loc2, _ = run(loc, rem, *pull)
check(p.returncode == 0 and names(loc2) == names(loc) and "0 version(s)" in p.stdout, f"pull twice: nothing ({p.stdout.strip()})")

# 3. a missing replica is received in full from the current version
loc = {"txg": 1, "log": [], "ds": {}}
p, loc, _ = run(loc, source(), *pull)
check(p.returncode == 0 and names(loc) == ["2030-12-10"] and accepted(loc) == ["2030-12-10"] and loc["ds"][G]["ro"] == "on", f"pull into nothing: the current version in full ({p.stderr.strip()})")

# 4. REFUSALS, the replica unchanged
def refused(loc, rem, what, needle):
    before = json.dumps(loc["ds"], sort_keys=True)
    p, after, _ = run(loc, rem, *pull)
    check(p.returncode == 1 and "REFUSED" in p.stderr and needle in p.stderr, f"{what}: refused with '{needle}' ({p.stderr.strip()})")
    check(json.dumps(after["ds"], sort_keys=True) == before, f"{what}: the replica unchanged")

r = replica(); r["ds"][G]["content"] = "local-write"
refused(r, source(), "a replica written since its newest version", "diverged")
r = replica(); r["ds"][G]["snaps"][-1]["guid"] = "other"
refused(r, source(), "a replica whose newest version is another one", "differ")
r = replica(); r["ds"][G]["snaps"].append(snapv("local-snap", 6, "v5"))
refused(r, source(), "a replica whose newest snapshot the source does not have", "no common version")
r = replica(); r["ds"][G]["ro"] = "off"
refused(r, source(), "a replica that is open", "not readonly")
s = source()
for x in s["ds"][G]["snaps"]:
    x.pop("props", None)
refused(replica(), s, "a source without accepted versions", "no accepted version")

# 5. follow: pulls, then blocks on the source's next acceptance; when that wait ends without one (here: the source's wait fails, as a dropped connection
# does) it ends with 0 and nothing else runs (the next network event starts it again)
p, loc, rem = run(replica(), source(), "follow", "--from", "big", "--golden", G)
check(p.returncode == 0 and names(loc) == ["v4", "v5", "2030-12-10"] and "ended" in p.stdout, f"follow: one pull, then it ends with the connection ({p.stdout.strip()} {p.stderr.strip()})")

print("replica tool:", "FAIL" if fail else "all checks pass")
sys.exit(fail)
