# SPDX-License-Identifier: MIT OR Apache-2.0
# The seat tool (packages/nixvm-seat) against a SIMULATED pool: `zfs` on PATH is a stub with a model of datasets (origin, user properties, snapshots
# with their own properties), clone, rename (the snapshots go with it, refused onto an existing name), create, set/inherit, and `fuser`/`udevadm`
# stubs (a device is open while a marker file exists). Run by the flake check `seat-tool`:
#   python3 seat-test.py <path of the nixvm-seat binary>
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
a = sys.argv[1:]
def save():
    with open(st + ".tmp", "w") as f:
        json.dump(m, f)
    os.replace(st + ".tmp", st)
def die(msg):
    print(msg, file=sys.stderr); sys.exit(1)
def snap(n):
    d, _, s = n.partition("@")
    for x in ds.get(d, {}).get("snaps", []):
        if x["n"] == s:
            return x
    return None
log.append(" ".join(a)); save()
v = a[0]
if v == "list":
    tgt = a[-1]
    cols = a[a.index("-o") + 1].split(",")
    if "-t" in a:
        d = ds.get(tgt)
        if d is None: die("no dataset")
        for x in sorted(d.get("snaps", []), key=lambda x: x["txg"]):
            print("\t".join({"name": f"{tgt}@{x['n']}", "createtxg": str(x["txg"]), "nixvm:accepted": x.get("props", {}).get("nixvm:accepted", "-")}[c] for c in cols))
        sys.exit(0)
    if "-d" in a:
        if tgt not in ds: die("no dataset")
        for n in sorted(ds):
            if n == tgt or (n.startswith(tgt + "/") and "/" not in n[len(tgt) + 1:]):
                print(n)
        sys.exit(0)
    ok = snap(tgt) is not None if "@" in tgt else tgt in ds
    if ok: print(tgt)
    sys.exit(0 if ok else 1)
if v == "get":
    tgt, prop = a[-1], a[-2]
    d = ds.get(tgt)
    if d is None: die("no dataset")
    print({"origin": d.get("origin") or "-", "used": d.get("used", "8K")}.get(prop, d.get("props", {}).get(prop, "-"))); sys.exit(0)
if v == "set":
    k, val = a[1].split("=", 1)
    x = snap(a[2]) if "@" in a[2] else ds.get(a[2])
    if x is None: die("no such dataset")
    x.setdefault("props", {})[k] = val; save(); sys.exit(0)
if v == "inherit":
    d = ds.get(a[-1])
    if d is None: die("no dataset")
    d.get("props", {}).pop(a[-2], None); save(); sys.exit(0)
if v == "clone":
    src, tgt = a[-2], a[-1]
    if snap(src) is None: die("no snapshot")
    if tgt in ds: die("dataset already exists")
    if tgt.rsplit("/", 1)[0] not in ds: die("parent does not exist")
    ds[tgt] = {"origin": src, "snaps": []}; save(); sys.exit(0)
if v == "create":
    tgt = a[-1]
    if tgt in ds: die("dataset already exists")
    ds[tgt] = {"snaps": [], "fs": True}; save(); sys.exit(0)
if v == "rename":
    src, tgt = a[-2], a[-1]
    if src not in ds: die("no dataset")
    if tgt in ds: die("dataset already exists")
    if tgt.rsplit("/", 1)[0] not in ds: die("parent does not exist")
    if os.environ.get("ZFAIL_RENAME") == src: die("stub: this rename fails")
    ds[tgt] = ds.pop(src)
    for d in ds.values():
        if d.get("origin", "").startswith(src + "@"):
            d["origin"] = tgt + d["origin"][len(src):]
    save(); sys.exit(0)
die("stub: unknown " + " ".join(a))
'''
FUSER = '''#!/bin/sh
[ -e "$ZBUSY" ]
'''
UDEVADM = '''#!/bin/sh
exit 0
'''

G = "p/vm/golden/win"
D = "p/vm/headless/win"
R = "p/vm/kept"


def pool():
    return {"txg": 30, "log": [], "ds": {
        "p": {"snaps": []}, "p/vm": {"snaps": []}, "p/vm/golden": {"snaps": []}, "p/vm/headless": {"snaps": []},
        G: {"snaps": [
            {"n": "v5", "txg": 5, "props": {"nixvm:accepted": "on"}},
            {"n": "2030-12-08-170017", "txg": 8},
            {"n": "2030-12-10", "txg": 10, "props": {"nixvm:accepted": "on"}},
        ]},
        D: {"origin": f"{G}@v5", "snaps": [{"n": "2030-12-09-030602", "txg": 9}], "used": "318M"},
    }}


tmp = tempfile.mkdtemp()
bindir = os.path.join(tmp, "bin")
os.makedirs(bindir)
for name, text in (("zfs", STUB.replace("#!/usr/bin/env python3", "#!" + sys.executable, 1)), ("fuser", FUSER), ("udevadm", UDEVADM)):
    with open(os.path.join(bindir, name), "w") as f:
        f.write(text)
    os.chmod(os.path.join(bindir, name), 0o755)
st_path = os.path.join(tmp, "state.json")
devroot = os.path.join(tmp, "dev")
busy = os.path.join(tmp, "busy")
save_file = os.path.join(tmp, "win.save")


def run(state, *args, extra_env=None):
    with open(st_path, "w") as f:
        json.dump(state, f)
    env = {**os.environ, "PATH": f"{bindir}:{os.environ['PATH']}", "ZSTATE": st_path, "NIXVM_SEAT_DEVROOT": devroot, "ZBUSY": busy, **(extra_env or {})}
    p = subprocess.run([TOOL, *args], capture_output=True, text=True, env=env)
    with open(st_path) as f:
        return p, json.load(f)


def kept_of(m):
    return sorted(n for n in m["ds"] if n.startswith(R + "/headless.win."))


def refused(state, args, what, needle, **kw):
    before = json.dumps(state["ds"], sort_keys=True)
    p, after = run(state, *args, **kw)
    check(p.returncode == 1 and "REFUSED" in p.stderr and needle in p.stderr, f"{what}: refused with '{needle}' ({p.stderr.strip()})")
    check(json.dumps(after["ds"], sort_keys=True) == before, f"{what}: nothing changed")


follow = ["follow", "--disk", D, "--golden", G, "--kept", R, "--save", save_file]

# 1. the golden moved on: the seat is made again from the current version, the old disk is kept with its snapshots
m = pool()
p, m = run(m, *follow)
check(p.returncode == 0, f"follow: {p.stderr}")
check(m["ds"][D]["origin"] == f"{G}@2030-12-10", f"follow: the seat is a clone of the current version ({m['ds'][D].get('origin')})")
k = kept_of(m)
check(len(k) == 1 and m["ds"][k[0]]["origin"] == f"{G}@v5" and m["ds"][k[0]]["snaps"][0]["n"] == "2030-12-09-030602", f"follow: the old disk is kept with its snapshots ({k})")
check(m["ds"][k[0]].get("props", {}).get("nixvm:kept-from") == D, "follow: the kept disk says what it was")
check(R in m["ds"] and f"{D}.next" not in m["ds"], "follow: the kept hull exists, nothing prepared is left")
check(not any(l.startswith("destroy") for l in m["log"]), "follow: never a destroy")

# 2. again: nothing to do
p, m2 = run(m, *follow)
check(p.returncode == 0 and "already follows" in p.stdout and kept_of(m2) == k, f"follow twice: nothing happens ({p.stdout.strip()})")

# 3. a newer version that is not accepted is not followed
m = pool()
m["ds"][G]["snaps"].append({"n": "2030-12-11", "txg": 11})
p, m = run(m, *follow)
check(m["ds"][D]["origin"] == f"{G}@2030-12-10", "follow: an unaccepted version is never followed")

# 4. REFUSALS that change nothing
os.makedirs(os.path.join(devroot, "p/vm/headless"), exist_ok=True)
open(os.path.join(devroot, D), "w").close()
open(busy, "w").close()
refused(pool(), follow, "the device is open", "is open")
os.remove(busy)
open(save_file, "w").close()
refused(pool(), follow, "a saved session exists", "saved session")
os.remove(save_file)
m = pool(); m["ds"][D]["origin"] = "p/other@x"
refused(m, follow, "not a clone of the golden", "not a clone of")
m = pool()
for x in m["ds"][G]["snaps"]:
    x.pop("props", None)
refused(m, follow, "no accepted version", "no accepted version")
m = pool(); m["ds"][f"{D}.next"] = {"origin": f"{G}@v5", "snaps": []}
refused(m, follow, "a prepared disk of another version", "decide by hand")

# 5. a held disk stays
m = pool(); m["ds"][D]["props"] = {"nixvm:hold": "on"}
p, m2 = run(m, *follow)
check(p.returncode == 0 and "held" in p.stdout and m2["ds"][D]["origin"] == f"{G}@v5", f"follow: a held disk stays ({p.stdout.strip()})")

# 6. the second rename fails: the disk is put back, the prepared clone stays and is reused by the next run
m = pool()
p, m = run(m, *follow, extra_env={"ZFAIL_RENAME": f"{D}.next"})
check(p.returncode == 1 and m["ds"][D]["origin"] == f"{G}@v5" and m["ds"][f"{D}.next"]["origin"] == f"{G}@2030-12-10" and kept_of(m) == [], f"a failed swap puts the disk back ({p.stderr.strip()})")
p, m = run(m, *follow)
check(p.returncode == 0 and m["ds"][D]["origin"] == f"{G}@2030-12-10" and f"{D}.next" not in m["ds"], f"the next run reuses the prepared clone ({p.stderr.strip()})")

# 7. a missing disk is made
m = pool(); del m["ds"][D]
p, m = run(m, *follow)
check(p.returncode == 0 and m["ds"][D]["origin"] == f"{G}@2030-12-10", f"follow: a missing disk is made ({p.stderr.strip()})")

# 8. back: the newest kept disk returns and is held; the replaced disk is kept; release lets it follow again
m = pool()
_, m = run(m, *follow)
import time
time.sleep(1.1)  # the kept names carry a stamp to the second
p, m = run(m, "back", "--disk", D, "--kept", R, "--save", save_file)
check(p.returncode == 0 and m["ds"][D]["origin"] == f"{G}@v5" and m["ds"][D].get("props", {}).get("nixvm:hold") == "on", f"back: the old disk returns, held ({p.stderr.strip()})")
k = kept_of(m)
check(len(k) == 1 and m["ds"][k[0]]["origin"] == f"{G}@2030-12-10", f"back: the replaced disk is kept ({k})")
p, m = run(m, *follow)
check("held" in p.stdout and m["ds"][D]["origin"] == f"{G}@v5", "follow after back: held")
p, m = run(m, "kept", "--disk", D, "--kept", R)
check(p.stdout.count("\n") == 1 and f"{G}@2030-12-10" in p.stdout, f"kept: lists the kept disk ({p.stdout.strip()})")
p, m = run(m, "release", "--disk", D)
time.sleep(1.1)
p, m = run(m, *follow)
check(p.returncode == 0 and m["ds"][D]["origin"] == f"{G}@2030-12-10" and len(kept_of(m)) == 2, f"release, then follow: the golden is followed again ({p.stderr.strip()})")
check(not any(l.startswith("destroy") for l in m["log"]), "back/release/follow: never a destroy")
refused(pool(), ["back", "--disk", D, "--kept", R], "back without a kept disk", "no kept disk")

print("seat tool:", "FAIL" if fail else "all checks pass")
sys.exit(fail)
