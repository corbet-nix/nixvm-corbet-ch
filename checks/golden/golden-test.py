# SPDX-License-Identifier: MIT OR Apache-2.0
# The golden tool (packages/nixvm-golden) against a SIMULATED pool: `zfs` on PATH is a stub with a model of datasets, snapshots, origins, clones, holds,
# local properties and the promote semantics of OpenZFS (the promoted clone takes the origin's snapshots up to and including its origin snapshot; the
# old parent becomes a clone of that snapshot; clones of moved snapshots keep standing on them). Run by the flake check `golden-tool`:
#   python3 golden-test.py <path of the nixvm-golden binary>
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
    json.dump(m, open(st, "w"))
def split(n):
    d, _, s = n.partition("@")
    return d, s
def snap(n):
    d, s = split(n)
    for x in ds.get(d, {}).get("snaps", []):
        if x["n"] == s:
            return x
    return None
def clones(n):
    return [d for d, v in ds.items() if v.get("origin") == n]
def out(lines):
    if lines:
        print("\n".join(lines))
def die(msg):
    print(msg, file=sys.stderr); sys.exit(1)
log.append(" ".join(a)); save()
v = a[0]
if v == "list":
    tgt = a[-1]
    if "-d" in a:
        d = ds.get(tgt)
        if d is None: die("no dataset")
        cols = a[a.index("-o") + 1].split(",")
        rows = []
        for x in sorted(d["snaps"], key=lambda x: x["txg"]):
            rows.append("\t".join({"name": f"{tgt}@{x['n']}", "createtxg": str(x["txg"])}[c] for c in cols))
        out(rows); sys.exit(0)
    ok = snap(tgt) is not None if "@" in tgt else tgt in ds
    if ok:
        print(tgt)
    sys.exit(0 if ok else 1)
if v == "get":
    tgt = a[-1]; prop = a[-2]
    if prop == "all":
        out([f"{k}\t{val}" for k, val in ds[tgt]["props"].items()]); sys.exit(0)
    if "@" in tgt:
        x = snap(tgt)
        if x is None: die("no snapshot")
        if prop == "createtxg": print(x["txg"])
        elif prop == "clones": print(",".join(clones(tgt)) or "")
        elif prop == "guid": print(x["guid"])
        sys.exit(0)
    d = ds.get(tgt)
    if d is None: die("no dataset")
    if prop == "origin": print(d.get("origin") or "-")
    elif prop == "written": print(d["written"])
    elif prop.startswith("written@"):
        s = prop.split("@", 1)[1]
        if snap(f"{tgt}@{s}") is None: die("no snapshot")
        print(d["written"])  # the snapshots after it are the plan's 0-byte dailies in this model
    else: print(d["props"].get(prop, "-"))
    sys.exit(0)
if v == "destroy":
    r = "-r" in a; tgt = a[-1]
    if "@" in tgt:
        x = snap(tgt)
        if x is None: die("no snapshot")
        if clones(tgt): die("snapshot has dependent clones")
        if x.get("holds"): die("snapshot is held")
        ds[split(tgt)[0]]["snaps"].remove(x); save(); sys.exit(0)
    d = ds[tgt]
    if d["snaps"] and not r: die("has children")
    for x in d["snaps"]:
        if clones(f"{tgt}@{x['n']}"): die("has dependent clones")
    del ds[tgt]; save(); sys.exit(0)
if v == "rename":
    src, dst = a[-2], a[-1]
    if "@" in src:
        x = snap(src); x["n"] = split(dst)[1]
        for d in ds.values():
            if d.get("origin") == src: d["origin"] = dst
        save(); sys.exit(0)
    if dst in ds: die("dataset exists")
    ds[dst] = ds.pop(src)
    for d in ds.values():
        o = d.get("origin")
        if o and split(o)[0] == src: d["origin"] = f"{dst}@{split(o)[1]}"
    save(); sys.exit(0)
if v == "promote":
    c = a[-1]; o = ds[c].get("origin")
    if not o: die("not a clone")
    od, os_ = split(o); otxg = snap(o)["txg"]
    moving = [x for x in ds[od]["snaps"] if x["txg"] <= otxg]
    names = {x["n"] for x in ds[c]["snaps"]}
    if any(x["n"] in names for x in moving): die("conflicting snapshot name")
    ds[od]["snaps"] = [x for x in ds[od]["snaps"] if x["txg"] > otxg]
    ds[c]["snaps"] = moving + ds[c]["snaps"]
    for d in ds.values():
        oo = d.get("origin")
        if oo and split(oo)[0] == od and split(oo)[1] in {x["n"] for x in moving}: d["origin"] = f"{c}@{split(oo)[1]}"
    ds[c]["origin"] = ds[od].get("origin") if ds[od].get("origin") != f"{c}@{os_}" else None
    ds[od]["origin"] = f"{c}@{os_}"
    ds[od]["written"] = 0
    save(); sys.exit(0)
if v == "set":
    k, _, val = a[1].partition("="); ds[a[2]]["props"][k] = val; save(); sys.exit(0)
die("stub: unknown " + " ".join(a))
'''


def snapshot(n, txg, holds=False):
    return {"n": n, "txg": txg, "guid": f"g-{n}-{txg}", "holds": holds}


G = "p/vm/golden/mac"
U = "p/vm/dev-9/mac"


def world(after_base=(), golden_written=0):
    # the golden: v4 (held), v5, v6 and a backup plan's daily; the updater was made from the newest snapshot (the daily) and holds its @clean and the
    # candidate; gpu/mac stands on v5, headless/mac on v6, the clone under verification (dev-0) on the candidate
    g = [snapshot("v4", 10, holds=True), snapshot("v5", 20), snapshot("v6", 30), snapshot("2026-12-08-030200", 40)]
    for k, n in enumerate(after_base):
        g.append(snapshot(n, 50 + k))
    return {"ds": {
        G: {"origin": None, "props": {"volsize": "3.45T", "readonly": "on", "org.example:keep": "x"}, "written": golden_written, "snaps": g},
        U: {"origin": f"{G}@2026-12-08-030200", "props": {"volsize": "3.45T"}, "written": 0,
            "snaps": [snapshot("clean", 45), snapshot("cand-20261209-0430", 48)]},
        "p/vm/gpu/mac": {"origin": f"{G}@v5", "props": {}, "written": 5, "snaps": [snapshot("clean", 25)]},
        "p/vm/headless/mac": {"origin": f"{G}@v6", "props": {}, "written": 7, "snaps": []},
        "p/vm/dev-0/mac": {"origin": f"{U}@cand-20261209-0430", "props": {}, "written": 1, "snaps": [snapshot("clean", 49)]},
    }, "log": []}


def run(m, *args, sidecar_dirs=("cand-20261209-0430",)):
    with tempfile.TemporaryDirectory() as t:
        bin_ = os.path.join(t, "bin")
        os.makedirs(bin_)
        open(os.path.join(bin_, "zfs"), "w").write(STUB.replace("#!/usr/bin/env python3", "#!" + sys.executable, 1))  # no /usr/bin/env in a build sandbox
        os.chmod(os.path.join(bin_, "zfs"), 0o755)
        side = os.path.join(t, "side")
        os.makedirs(side)
        for d in sidecar_dirs:
            os.makedirs(os.path.join(side, d))
        zstate = os.path.join(t, "z.json")
        json.dump(m, open(zstate, "w"))
        env = dict(os.environ, PATH=bin_ + ":" + os.environ["PATH"], ZSTATE=zstate)
        args = [a.replace("@SIDE@", side) for a in args]
        p = subprocess.run([TOOL, *args], capture_output=True, text=True, env=env)
        return p, json.load(open(zstate)), sorted(os.listdir(side))


def names(m, d):
    return [x["n"] for x in sorted(m["ds"][d]["snaps"], key=lambda x: x["txg"])]


def guids(m):
    return {f"{d}@{x['n']}": x["guid"] for d, v in m["ds"].items() for x in v["snaps"]}


ACCEPT = ["accept", "--golden", G, "--clone", U, "--candidate", "cand-20261209-0430", "--sidecars", "@SIDE@"]

# base: the newest snapshot, whatever its name
p, m, _ = run(world(), "base", G)
check(p.returncode == 0 and p.stdout.strip() == f"{G}@2026-12-08-030200", f"base is the newest snapshot: {p.stdout!r} {p.stderr!r}")

# accept, the weekly case: one more daily snapshot came after the base
before = world(after_base=["2026-12-09-030200"])
p, m, side = run(before, *ACCEPT, "--version", "v7")
check(p.returncode == 0, f"accept succeeds: {p.stderr.strip()}")
check(names(m, G) == ["v4", "v5", "v6", "2026-12-08-030200", "v7"], f"the golden's line ends base -> v7: {names(m, G)}")
check(U not in m["ds"], "the clone's name is gone (it is the golden now)")
check(m["ds"][G]["props"].get("readonly") == "on" and m["ds"][G]["props"].get("org.example:keep") == "x" and m["ds"][G].get("origin") is None,
      f"the golden keeps its local properties and has no origin: {m['ds'][G]}")
check(m["ds"]["p/vm/gpu/mac"]["origin"] == f"{G}@v5" and m["ds"]["p/vm/headless/mac"]["origin"] == f"{G}@v6", "the working disks still stand on v5 and v6")
check(m["ds"]["p/vm/dev-0/mac"]["origin"] == f"{G}@v7", f"the clone under verification stands on v7: {m['ds']['p/vm/dev-0/mac']['origin']}")
gb, ga = guids(before), guids(m)
check(all(ga.get(f"{G}@{n}") == gb[f"{G}@{n}"] for n in ("v4", "v5", "v6", "2026-12-08-030200")), "the moved snapshots keep their guids")
check(ga.get(f"{G}@v7") == gb[f"{U}@cand-20261209-0430"], "v7 IS the candidate (nothing copied)")
check(not any(x["n"] in ("2026-12-09-030200", "clean") for x in m["ds"][G]["snaps"]), "the daily after the base and the clone's @clean did not join the golden")
check(any(x["n"] == "v4" and x["holds"] for x in m["ds"][G]["snaps"]), "the hold on v4 stays")
check(side == ["v7"], f"the sidecar files cand-<tag> became v7: {side}")
check(not any(l.startswith(("send", "receive")) for l in m["log"]), "no send or receive")

# refusals change nothing
for what, w, ver, dirs in (
    ("a version came after the base", world(after_base=["v8"]), "v9", ("cand-20261209-0430",)),
    ("the golden was written since the base", world(golden_written=4096), "v7", ("cand-20261209-0430",)),
    ("a stranger snapshot after the base", world(after_base=["manual"]), "v7", ("cand-20261209-0430",)),
    ("the version is not above the existing ones", world(), "v6", ("cand-20261209-0430",)),
    ("the sidecar files are missing", world(), "v7", ()),
):
    p, m, side = run(w, *ACCEPT, "--version", ver, sidecar_dirs=dirs)
    check(p.returncode != 0 and "REFUSED" in p.stderr, f"{what}: refused ({p.returncode}, {p.stderr.strip()[:120]})")
    check(m["ds"] == w["ds"], f"{what}: nothing changed")

# prune: newest three, the ones in use, the held one; the updater goes when free; the sidecars of what went
w = world()
w["ds"][G]["snaps"] += [snapshot("v7", 60), snapshot("v8", 70), snapshot("v9", 80)]
w["ds"]["p/vm/dev-0/mac"]["origin"] = f"{G}@v9"
del w["ds"][U]
p, m, side = run(w, "prune", "--golden", G, "--updater", U, "--sidecars", "@SIDE@", sidecar_dirs=("v4", "v5", "v6", "v7", "v8", "v9", "cand-x"))
check(p.returncode == 0, f"prune succeeds: {p.stderr.strip()}")
check(names(m, G) == ["v4", "v5", "v6", "2026-12-08-030200", "v7", "v8", "v9"], f"kept: v4 (held), v5, v6 (in use), the newest three, the daily: {names(m, G)}")
w["ds"]["p/vm/gpu/mac"]["origin"] = f"{G}@v9"
w["ds"]["p/vm/headless/mac"]["origin"] = f"{G}@v9"
p, m, side = run(w, "prune", "--golden", G, "--updater", U, "--sidecars", "@SIDE@", sidecar_dirs=("v4", "v5", "v6", "v7", "v8", "v9", "cand-x"))
check(names(m, G) == ["v4", "2026-12-08-030200", "v7", "v8", "v9"], f"v5 and v6 go once nothing uses them: {names(m, G)}")
check(side == ["v4", "v7", "v8", "v9"], f"the sidecars of v5, v6 and the stale candidate went: {side}")
w2 = world()
w2["ds"]["p/vm/dev-0/mac"]["origin"] = f"{G}@v6"
p, m, _ = run(w2, "prune", "--golden", G, "--updater", U)
check(U not in m["ds"], "a free updater is destroyed")
p, m, _ = run(world(), "prune", "--golden", G, "--updater", U)
check(U in m["ds"], "an updater a clone stands on is kept")

sys.exit(fail)
