# SPDX-License-Identifier: MIT OR Apache-2.0
# The golden tool (packages/nixvm-golden) against a SIMULATED pool: `zfs` on PATH is a stub with a model of datasets, snapshots (createtxg, holds),
# clones, the readonly property, a block "content" counter that writes change and `zfs rollback` restores, and OpenZFS's rollback rule (only to the
# newest snapshot without -r). Run by the flake check `golden-tool`:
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
def die(msg):
    print(msg, file=sys.stderr); sys.exit(1)
log.append(" ".join(a)); save()
v = a[0]
if v == "list":
    tgt = a[-1]
    if "-t" in a:
        d = ds.get(tgt)
        if d is None: die("no dataset")
        cols = a[a.index("-o") + 1].split(",")
        rows = ["\t".join({"name": f"{tgt}@{x['n']}", "createtxg": str(x["txg"])}[c] for c in cols) for x in sorted(d["snaps"], key=lambda x: x["txg"])]
        if rows: print("\n".join(rows))
        sys.exit(0)
    ok = snap(tgt) is not None if "@" in tgt else tgt in ds
    if ok: print(tgt)
    sys.exit(0 if ok else 1)
if v == "get":
    tgt, prop = a[-1], a[-2]
    if "@" in tgt:
        x = snap(tgt)
        if x is None: die("no snapshot")
        print({"createtxg": str(x["txg"]), "clones": ",".join(clones(tgt))}[prop]); sys.exit(0)
    d = ds.get(tgt)
    if d is None: die("no dataset")
    if prop.startswith("written@"):
        x = snap(tgt + "@" + prop.split("@", 1)[1])
        if x is None: die("no snapshot")
        print("0" if x["content"] == d["content"] else "4096"); sys.exit(0)
    print({"readonly": d["ro"], "origin": d.get("origin") or "-"}[prop]); sys.exit(0)
if v == "set":
    k, val = a[1].split("="); d = ds[a[2]]
    if k == "readonly": d["ro"] = val
    save(); sys.exit(0)
if v == "snapshot":
    d, s = split(a[-1])
    if snap(a[-1]): die("dataset already exists")
    m["txg"] += 1; ds[d]["snaps"].append({"n": s, "txg": m["txg"], "content": ds[d]["content"]}); save(); sys.exit(0)
if v == "destroy":
    tgt = a[-1]; x = snap(tgt)
    if x is None: die("no snapshot")
    if clones(tgt): die("snapshot has dependent clones")
    if x.get("holds"): die("snapshot is held")
    ds[split(tgt)[0]]["snaps"].remove(x); save(); sys.exit(0)
if v == "rollback":
    if "-r" in a or "-R" in a: die("the tool must never roll back with -r/-R")
    tgt = a[-1]; d, _ = split(tgt); x = snap(tgt)
    if max(y["txg"] for y in ds[d]["snaps"]) != x["txg"]: die("more recent snapshots exist; use -r")
    ds[d]["content"] = x["content"]; save(); sys.exit(0)
die("stub: unknown " + " ".join(a))
'''


def pool(**extra):
    g = "p/vm/golden/win"
    m = {"txg": 10, "log": [], "ds": {
        g: {"ro": "on", "content": "v5", "snaps": [
            {"n": "v2", "txg": 2, "content": "v2", "holds": ["image-keep"]},
            {"n": "v5", "txg": 5, "content": "v5"},
            {"n": "2026-12-08-170017", "txg": 8, "content": "v5"},
        ]},
        "p/vm/dev-0/win": {"ro": "off", "content": "v5", "snaps": [], "origin": f"{g}@v5"},
        "p/vm/golden/mac": {"ro": "on", "content": "m", "snaps": []},
    }}
    m.update(extra)
    return g, m


def run(state, *args):
    with open(st_path, "w") as f:
        json.dump(state, f)
    p = subprocess.run([TOOL, *args], capture_output=True, text=True, env={**os.environ, "PATH": f"{bindir}:{os.environ['PATH']}", "ZSTATE": st_path})
    with open(st_path) as f:
        return p, json.load(f)


def snaps(m, g):
    return [x["n"] for x in sorted(m["ds"][g]["snaps"], key=lambda x: x["txg"])]


def write(m, g, content):
    m["ds"][g]["content"] = content


tmp = tempfile.mkdtemp()
bindir = os.path.join(tmp, "bin")
os.makedirs(bindir)
with open(os.path.join(bindir, "zfs"), "w") as f:
    f.write(STUB.replace("#!/usr/bin/env python3", "#!" + sys.executable, 1))
os.chmod(os.path.join(bindir, "zfs"), 0o755)
st_path = os.path.join(tmp, "state.json")
D = "2026-12-10"

# 1. the passing day: open (the freeze) -> the update writes the head -> close; the freeze is the newest version, the head is the new golden
g, m = pool()
p, m = run(m, "open", "--golden", g, "--date", D)
check(p.returncode == 0, f"open: {p.stderr}")
check(snaps(m, g)[-1] == D and m["ds"][g]["ro"] == "off", "open: the freeze is the newest snapshot and the golden is writable")
check(next(x for x in m["ds"][g]["snaps"] if x["n"] == D)["content"] == "v5", "open: the freeze holds the golden as it was before the update")
write(m, g, "updated")
p, m = run(m, "close", "--golden", g, "--date", D)
check(p.returncode == 0, f"close: {p.stderr}")
check(m["ds"][g]["ro"] == "on" and m["ds"][g]["content"] == "updated" and snaps(m, g)[-1] == D, "close: readonly, the updated head is the golden, the freeze stays")
p, _ = run(m, "base", g)
check(p.stdout.strip() == f"{g}@{D}", f"base: the newest version is the freeze (clones run one update behind) ({p.stdout.strip()})")
# a second run of the same day after a passing one is refused (something was written since the freeze)
refused_m = m

# 2. the failing day: open -> write -> rollback: the golden is what it was, the freeze stays as a version, readonly
g, m = pool()
_, m = run(m, "open", "--golden", g, "--date", D)
write(m, g, "broken")
p, m = run(m, "rollback", "--golden", g, "--date", D)
check(p.returncode == 0, f"rollback: {p.stderr}")
check(m["ds"][g]["content"] == "v5" and m["ds"][g]["ro"] == "on", "rollback: the content before the update, readonly")
check(snaps(m, g) == ["v2", "v5", "2026-12-08-170017", D], f"rollback: the freeze stays, nothing else is left ({snaps(m, g)})")
check(not any("-r" in l.split() for l in m["log"] if l.startswith("rollback")), "rollback: never -r")
# 2b. the same day again after the rollback: nothing written since the freeze, so it is reused
p, m = run(m, "open", "--golden", g, "--date", D)
check(p.returncode == 0 and m["ds"][g]["ro"] == "off" and snaps(m, g).count(D) == 1, f"open again the same day after a rollback reuses the freeze ({p.stderr})")

# 3. REFUSALS that change nothing
def refused(state, args, what, needle):
    before = json.dumps(state["ds"], sort_keys=True)
    p, after = run(state, *args)
    check(p.returncode == 1 and "REFUSED" in p.stderr and needle in p.stderr, f"{what}: refused with '{needle}' ({p.stderr.strip()})")
    check(json.dumps(after["ds"], sort_keys=True) == before, f"{what}: nothing changed")

refused(refused_m, ["open", "--golden", "p/vm/golden/win", "--date", D], "a second run after a passing one the same day", "already ran")
g, m = pool()
_, m = run(m, "open", "--golden", g, "--date", D)
refused(m, ["open", "--golden", g, "--date", D], "open twice", "a run is open")
# a backup snapshot slipped in after the freeze
m["txg"] += 1; m["ds"][g]["snaps"].append({"n": "2026-12-10-030000", "txg": m["txg"], "content": "x"})
refused(m, ["close", "--golden", g, "--date", D], "close with a later snapshot", "not")
refused(m, ["rollback", "--golden", g, "--date", D], "rollback over a foreign snapshot", "decide by hand")
g, m = pool()
refused(m, ["close", "--golden", g, "--date", D], "close without open", "was not opened")
refused(m, ["rollback", "--golden", g, "--date", D], "rollback without a freeze", "nothing to roll back")
refused(m, ["open", "--golden", g, "--date", "v6"], "a date that is not a date", "YYYY-MM-DD")
m["ds"][g]["ro"] = "off"
refused(m, ["open", "--golden", g, "--date", D], "open a writable golden", "not readonly")

# 4. closed: the backup plan's pre-snapshot command
g, m = pool()
p, _ = run(m, "closed", g, "p/vm/golden/mac")
check(p.returncode == 0, f"closed: every golden closed ({p.stderr})")
_, m = run(m, "open", "--golden", g, "--date", D)
p, _ = run(m, "closed", g, "p/vm/golden/mac")
check(p.returncode == 1 and "open" in p.stderr, "closed: an open golden says no")

# 5. prune: dated versions only, keep N, a used one stays, v<N> never
g, m = pool()
for i, d in enumerate(["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04"]):
    m["ds"][g]["snaps"].append({"n": d, "txg": 20 + i, "content": d})
m["ds"]["p/vm/dev-0/win"]["origin"] = f"{g}@2026-12-01"
p, m = run(m, "prune", "--golden", g, "--keep", "2")
check(p.returncode == 0, f"prune: {p.stderr}")
check(snaps(m, g) == ["v2", "v5", "2026-12-08-170017", "2026-12-01", "2026-12-03", "2026-12-04"], f"prune: newest 2, the used one, no v<N> touched ({snaps(m, g)})")
refused(pool()[1], ["prune", "--golden", g], "prune without the owner's number", "positive number")

print("golden tool:", "FAIL" if fail else "all checks pass")
sys.exit(fail)
