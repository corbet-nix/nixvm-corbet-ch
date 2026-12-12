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
    # atomically: a waiter's `zfs list` may read while another call writes
    with open(st + ".tmp", "w") as f:
        json.dump(m, f)
    os.replace(st + ".tmp", st)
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
        rows = ["\t".join({"name": f"{tgt}@{x['n']}", "createtxg": str(x["txg"]), "nixvm:accepted": x.get("accepted", "-")}[c] for c in cols) for x in sorted(d["snaps"], key=lambda x: x["txg"])]
        if rows: print("\n".join(rows))
        sys.exit(0)
    ok = snap(tgt) is not None if "@" in tgt else tgt in ds
    if ok: print(tgt)
    sys.exit(0 if ok else 1)
# written@S of T: 0 when T holds S's content, or only freed blocks of it (a discard: "trimmed_from"); referenced: "ref", 1000 by default
def written(t, s):
    return "0" if t["content"] == s["content"] or t.get("trimmed_from") == s["content"] else "4096"
if v == "get":
    tgt, prop = a[-1], a[-2]
    if "@" in tgt:
        x = snap(tgt)
        if x is None: die("no snapshot")
        if prop.startswith("written@"):
            y = snap(split(tgt)[0] + "@" + prop.split("@", 1)[1])
            if y is None or y["txg"] > x["txg"]: die("no such earlier snapshot")
            print(written(x, y)); sys.exit(0)
        print({"createtxg": str(x["txg"]), "clones": ",".join(clones(tgt)), "referenced": str(x.get("ref", 1000))}[prop]); sys.exit(0)
    d = ds.get(tgt)
    if d is None: die("no dataset")
    if prop.startswith("written@"):
        x = snap(tgt + "@" + prop.split("@", 1)[1])
        if x is None: die("no snapshot")
        print(written(d, x)); sys.exit(0)
    print({"readonly": d["ro"], "origin": d.get("origin") or "-", "referenced": str(d.get("ref", 1000))}[prop]); sys.exit(0)
if v == "set":
    k, val = a[1].split("=")
    if "@" in a[2]:
        x = snap(a[2])
        if x is None: die("no snapshot")
        if k != "nixvm:accepted": die("stub: only nixvm:accepted is set on a snapshot")
        x["accepted"] = val; save(); sys.exit(0)
    d = ds[a[2]]
    if k == "readonly": d["ro"] = val
    save(); sys.exit(0)
if v == "snapshot":
    d, s = split(a[-1])
    if snap(a[-1]): die("dataset already exists")
    m["txg"] += 1; ds[d]["snaps"].append({"n": s, "txg": m["txg"], **{k: ds[d][k] for k in ("content", "ref", "trimmed_from") if k in ds[d]}}); save(); sys.exit(0)
if v == "destroy" and "@" not in a[-1]:
    tgt = a[-1]
    if tgt not in ds: die("no dataset")
    if "-r" not in a: die("stub: a dataset is destroyed with -r")
    del ds[tgt]; save(); sys.exit(0)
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
    ds[d]["content"] = x["content"]
    for k in ("ref", "trimmed_from"):
        ds[d].pop(k, None)
        if k in x: ds[d][k] = x[k]
    save(); sys.exit(0)
die("stub: unknown " + " ".join(a))
'''


def pool(**extra):
    g = "p/vm/golden/win"
    m = {"txg": 10, "log": [], "ds": {
        g: {"ro": "on", "content": "v5", "snaps": [
            {"n": "v2", "txg": 2, "content": "v2", "holds": ["image-keep"]},
            {"n": "v5", "txg": 5, "content": "v5"},
            {"n": "2030-12-08-170017", "txg": 8, "content": "v5"},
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
D = "2030-12-10"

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
check(snaps(m, g) == ["v2", "v5", "2030-12-08-170017", D], f"rollback: the freeze stays, nothing else is left ({snaps(m, g)})")
check(not any("-r" in l.split() for l in m["log"] if l.startswith("rollback")), "rollback: never -r")
# 2b. the same day again after the rollback: nothing written since the freeze, so it is reused
p, m = run(m, "open", "--golden", g, "--date", D)
check(p.returncode == 0 and m["ds"][g]["ro"] == "off" and snaps(m, g).count(D) == 1, f"open again the same day after a rollback reuses the freeze ({p.stderr})")

# 2c. THE SAME DAY, A RUN MEETS ITS OWN FREEZE: run 1 froze @D and was rolled back; run 2 opens again, updates, and passes. Nothing new is frozen.
g, m = pool()
_, m = run(m, "open", "--golden", g, "--date", D)
write(m, g, "broken")
_, m = run(m, "rollback", "--golden", g, "--date", D)
p, m = run(m, "open", "--golden", g, "--date", D)
check(p.returncode == 0 and "earlier run of the day" in p.stdout and snaps(m, g)[-1] == D, f"2c: the second run reuses its own freeze ({p.stderr})")
write(m, g, "updated")
p, m = run(m, "close", "--golden", g, "--date", D)
check(p.returncode == 0 and m["ds"][g]["ro"] == "on" and m["ds"][g]["content"] == "updated", f"2c: the second run closes ({p.stderr})")
check(snaps(m, g) == ["v2", "v5", "2030-12-08-170017", D], f"2c: one freeze, nothing else ({snaps(m, g)})")

# 2d. THE SAME DAY WITH A BACKUP SNAPSHOT AFTER THE FREEZE (@D, then a backup run's @D-094132, both of the same content):
# the next run reuses the freeze, a failure rolls back without destroying the backup snapshot, and a later run still opens and closes over it.
B = f"{D}-094132"
g, m = pool()
_, m = run(m, "open", "--golden", g, "--date", D)
_, m = run(m, "rollback", "--golden", g, "--date", D)
m["txg"] += 1; m["ds"][g]["snaps"].append({"n": B, "txg": m["txg"], "content": m["ds"][g]["content"]})
p, m = run(m, "open", "--golden", g, "--date", D)
check(p.returncode == 0 and m["ds"][g]["ro"] == "off" and B in p.stdout, f"2d: open reuses the freeze across the backup snapshot ({p.stderr.strip()})")
check(snaps(m, g) == ["v2", "v5", "2030-12-08-170017", D, B], f"2d: open takes no second freeze ({snaps(m, g)})")
write(m, g, "broken")
p, m = run(m, "rollback", "--golden", g, "--date", D)
check(p.returncode == 0 and m["ds"][g]["content"] == "v5" and m["ds"][g]["ro"] == "on", f"2d: the rollback returns to the freeze's content ({p.stderr.strip()})")
check(snaps(m, g) == ["v2", "v5", "2030-12-08-170017", D, B], f"2d: the rollback destroys nothing ({snaps(m, g)})")
check(not any("-r" in l.split() for l in m["log"] if l.startswith("rollback")), "2d: never -r")
p, m = run(m, "open", "--golden", g, "--date", D)
write(m, g, "updated")
p, m = run(m, "close", "--golden", g, "--date", D)
check(p.returncode == 0 and m["ds"][g]["ro"] == "on" and m["ds"][g]["content"] == "updated", f"2d: a later run closes over the backup snapshot ({p.stderr.strip()})")
p, _ = run(m, "base", g)
check(p.stdout.strip() == f"{g}@{D}", f"2d: the backup snapshot is no version; the freeze is ({p.stdout.strip()})")
p, _ = run(m, "open", "--golden", g, "--date", D)
check(p.returncode == 1 and "already ran" in p.stderr, f"2d: after the passing run the day is done ({p.stderr.strip()})")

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
# a snapshot slipped in DURING the run, after it wrote: it differs from the freeze
write(m, g, "x")
m["txg"] += 1; m["ds"][g]["snaps"].append({"n": "2030-12-10-030000", "txg": m["txg"], "content": "x"})
refused(m, ["close", "--golden", g, "--date", D], "close with a later snapshot", "differs from it")
refused(m, ["rollback", "--golden", g, "--date", D], "rollback over a foreign snapshot", "decide by hand")
# a later snapshot with nothing written but blocks freed (a discard) is not the freeze either
g, m = pool()
_, m = run(m, "open", "--golden", g, "--date", D)
_, m = run(m, "rollback", "--golden", g, "--date", D)
m["txg"] += 1; m["ds"][g]["snaps"].append({"n": "2030-12-10-120000", "txg": m["txg"], "content": "v5-trimmed", "trimmed_from": "v5", "ref": 900})
refused(m, ["open", "--golden", g, "--date", D], "open across a later snapshot that freed blocks", "differs from it")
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
for i, d in enumerate(["2030-12-01", "2030-12-02", "2030-12-03", "2030-12-04"]):
    m["ds"][g]["snaps"].append({"n": d, "txg": 20 + i, "content": d})
m["ds"]["p/vm/dev-0/win"]["origin"] = f"{g}@2030-12-01"
p, m = run(m, "prune", "--golden", g, "--keep", "2")
check(p.returncode == 0, f"prune: {p.stderr}")
check(snaps(m, g) == ["v2", "v5", "2030-12-08-170017", "2030-12-01", "2030-12-03", "2030-12-04"], f"prune: newest 2, the used one, no v<N> touched ({snaps(m, g)})")
refused(pool()[1], ["prune", "--golden", g], "prune without the owner's number", "positive number")

# 5b. prune with the temporary area: a version whose ONLY clones are old disks under it is retired and the disks go with it; a live clone or an old
# disk outside the area keeps its version; without --tmp nothing of the area is touched
g, m = pool()
for i, d in enumerate(["2030-12-01", "2030-12-02", "2030-12-03", "2030-12-04"]):
    m["ds"][g]["snaps"].append({"n": d, "txg": 20 + i, "content": d})
m["ds"]["p/vm/tmp/gpu.win.1"] = {"origin": f"{g}@2030-12-01", "snaps": [], "ro": "off"}
m["ds"]["p/vm/tmp/gpu.win.2"] = {"origin": f"{g}@2030-12-01", "snaps": [], "ro": "off"}
m["ds"]["p/vm/tmp/gpu.win.3"] = {"origin": f"{g}@2030-12-02", "snaps": [], "ro": "off"}
m["ds"]["p/vm/other/win"] = {"origin": f"{g}@2030-12-02", "snaps": [], "ro": "off"}
p, m2 = run(m, "prune", "--golden", g, "--keep", "2")
check("p/vm/tmp/gpu.win.1" in m2["ds"] and f"2030-12-01" in snaps(m2, g), "prune without --tmp: old disks and their version stay")
p, m = run(m, "prune", "--golden", g, "--keep", "2", "--tmp", "p/vm/tmp")
check(p.returncode == 0, f"prune --tmp: {p.stderr}")
check("p/vm/tmp/gpu.win.1" not in m["ds"] and "p/vm/tmp/gpu.win.2" not in m["ds"] and "2030-12-01" not in snaps(m, g), f"prune --tmp: the version and both old disks cloned from it are gone ({snaps(m, g)})")
check("p/vm/tmp/gpu.win.3" in m["ds"] and "2030-12-02" in snaps(m, g) and "p/vm/other/win" in m["ds"], "prune --tmp: a version a live clone also uses stays with its old disk")

# 6. ACCEPTANCE: accept marks a version and publishes the event; current is the newest accepted version; wait blocks until it moves
pub = os.path.join(tmp, "publish")
g, m = pool()
refused(m, ["current", g], "current without an accepted version", "no accepted version")
p, m = run(m, "accept", f"{g}@v5", "--publish", pub)
check(p.returncode == 0, f"accept v5: {p.stderr}")
check(open(os.path.join(pub, "p_vm_golden_win")).read() == f"{g}@v5\n", "accept: the event file names the accepted version")
p, _ = run(m, "current", g)
check(p.returncode == 0 and p.stdout.strip() == f"{g}@v5", f"current: v5 ({p.stdout.strip()} {p.stderr.strip()})")
refused(m, ["accept", f"{g}@2030-12-08-170017", "--publish", pub], "accept a backup snapshot", "not a version")
refused(m, ["accept", f"{g}@v9", "--publish", pub], "accept a version that does not exist", "does not exist")
refused(m, ["accept", g, "--publish", pub], "accept without a version", "GOLDEN@VERSION")
m["txg"] += 1; m["ds"][g]["snaps"].append({"n": D, "txg": m["txg"], "content": "updated"})
p, _ = run(m, "current", g)
check(p.stdout.strip() == f"{g}@v5", f"current: an unaccepted newer version is not current ({p.stdout.strip()})")
p, m = run(m, "accept", f"{g}@{D}", "--publish", pub)
p, _ = run(m, "accepted", g)
check(p.stdout.split() == [f"{g}@v5", f"{g}@{D}"], f"accepted: oldest first, versions only ({p.stdout.split()})")
p, _ = run(m, "current", g)
check(p.stdout.strip() == f"{g}@{D}", f"current after the second accept ({p.stdout.strip()})")
# wait: returns at once when the caller is behind
p, _ = run(m, "wait", g, f"{g}@v5", "--publish", pub)
check(p.returncode == 0 and p.stdout.strip() == f"{g}@{D}", f"wait: a caller behind gets the current version at once ({p.stdout.strip()} {p.stderr.strip()})")
refused(m, ["wait", g, f"{g}@v5", "--publish", os.path.join(tmp, "nowhere")], "wait without a publish directory", "no publish directory")
# wait: blocks while the caller has the current version, and wakes on the next acceptance (no timer: the event file)
import time
with open(st_path, "w") as f:
    json.dump(m, f)
env = {**os.environ, "PATH": f"{bindir}:{os.environ['PATH']}", "ZSTATE": st_path}
w = subprocess.Popen([TOOL, "wait", g, f"{g}@{D}", "--publish", pub], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
time.sleep(1.0)
check(w.poll() is None, "wait: blocks while the caller has the current version")
with open(st_path) as f:
    m = json.load(f)
m["txg"] += 1; m["ds"][g]["snaps"].append({"n": "v6", "txg": m["txg"], "content": "v6"})
with open(st_path + ".tmp", "w") as f:
    json.dump(m, f)
os.replace(st_path + ".tmp", st_path)
a = subprocess.run([TOOL, "accept", f"{g}@v6", "--publish", pub], capture_output=True, text=True, env=env)
check(a.returncode == 0, f"accept v6 while a waiter blocks: {a.stderr}")
try:
    out, err = w.communicate(timeout=20)
    check(w.returncode == 0 and out.strip() == f"{g}@v6", f"wait: woken by the acceptance ({out.strip()} {err.strip()})")
except subprocess.TimeoutExpired:
    w.kill()
    check(False, "wait: not woken by the acceptance within 20 s")

print("golden tool:", "FAIL" if fail else "all checks pass")
sys.exit(fail)
