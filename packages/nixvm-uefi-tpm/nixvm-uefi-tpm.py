# SPDX-License-Identifier: MIT OR Apache-2.0
"""nixvm-uefi-tpm: a VM's UEFI variable store and TPM state as VM CONFIGURATION, not as files that travel with a disk image.

A VM's firmware state has three parts:
  DECLARED   what the configuration says (boot entries, boot order, Secure Boot keys): rendered into a variable store at BUILD time (`render`,
             then virt-fw-vars in the package's `vars` function), a store path, no secret in it;
  CARRIED    what the guest wrote once and depends on, kept as a SECRET beside the VM's other secrets: the UEFI variables under the vendor GUIDs
             the guest writes (Windows: its boot policy, its VSM key, the cached EK public), and the whole swtpm state file (the TPM's seeds and
             its NV area; swtpm has no way to load seeds alone);
  RUNTIME    everything else the firmware and the TPM change while the VM runs (counters, the clock, the null hierarchy's seed, the firmware's own
             variables): never kept; a cold start begins again from DECLARED + CARRIED.

  nixvm-uefi-tpm render DECL.json
      print the virt-fw-vars JSON of the declared variables (DECL: {"boot": [...], "bootOrder": [...]}, see `load_option`).
  nixvm-uefi-tpm install --declared VARS.fd --carried CARRIED.json --tpm-state STATE.b64 --nvram OUT.fd --tpm-dir DIR [--force | --keep-on-drift]
      a COLD START's state: OUT.fd = the declared store + the carried variables; DIR holds only the carried TPM state (tpm2-00.permall).
      REFUSED, nothing written, when the previous OUT.fd drifted (see `drift`) unless --force: the guest changed something it depends on, and the
      carried secret has to be captured again before it is thrown away; with --keep-on-drift it writes nothing either, says KEPT and exits 3 (a
      seat that starts on its own last state rather than not at all). Never used for a restore from a saved state (that one carries its own).
  nixvm-uefi-tpm drift --declared VARS.fd --carried CARRIED.json --nvram RUN.fd
      exit 1 and one line per variable when RUN.fd differs from DECLARED + CARRIED in a declared or carried variable, has a NEW variable under a
      carried vendor GUID, or has Secure Boot keys the declaration does not have.
  nixvm-uefi-tpm capture --nvram RUN.fd --vendor GUID...
      print the CARRIED JSON of RUN.fd (the variables under the given vendor GUIDs), for `sops set --value-stdin`; never to a terminal.
"""
import argparse
import base64
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import uuid

EFI_GLOBAL = "8be4df61-93ca-11d2-aa0d-00e098032b8c"
IMAGE_SECURITY = "d719b2cb-3d3a-4596-a3bc-dad00e67656f"
SECURE_BOOT_KEYS = {("PK", EFI_GLOBAL), ("KEK", EFI_GLOBAL), ("db", IMAGE_SECURITY), ("dbx", IMAGE_SECURITY)}
NV_BS_RT = 7
VIRT_FW_VARS = os.environ.get("VIRT_FW_VARS", "virt-fw-vars")


def die(msg):
    print(f"REFUSED: {msg}", file=sys.stderr)
    sys.exit(1)


def ucs2z(s):
    return (s + "\0").encode("utf-16-le")


def load_option(e):
    """EFI_LOAD_OPTION of one declared boot entry: {"number": 3, "title": "...", "partition": {"number", "start", "size", "guid"} (a GPT
    hard-drive node, sectors), "path": "\\EFI\\...", "optionalData": "<hex>", "active": true}"""
    p = e["partition"]
    hd = struct.pack("<BBH", 4, 1, 42) + struct.pack("<IQQ", p["number"], p["start"], p["size"]) + uuid.UUID(p["guid"]).bytes_le + bytes([2, 2])
    fp_path = ucs2z(e["path"])
    fp = struct.pack("<BBH", 4, 4, 4 + len(fp_path)) + fp_path
    end = bytes([0x7F, 0xFF, 4, 0])
    dp = hd + fp + end
    attrs = 1 if e.get("active", True) else 0
    return struct.pack("<IH", attrs, len(dp)) + ucs2z(e["title"]) + dp + bytes.fromhex(e.get("optionalData", ""))


def render(decl):
    out = []
    for e in decl.get("boot", []):
        out.append({"name": f"Boot{e['number']:04X}", "guid": EFI_GLOBAL, "attr": NV_BS_RT, "data": load_option(e).hex()})
    if decl.get("bootOrder"):
        out.append({"name": "BootOrder", "guid": EFI_GLOBAL, "attr": NV_BS_RT, "data": b"".join(struct.pack("<H", n) for n in decl["bootOrder"]).hex()})
    return {"version": 2, "variables": out}


def read_vars(fd):
    with tempfile.TemporaryDirectory() as t:
        j = os.path.join(t, "v.json")
        p = subprocess.run([VIRT_FW_VARS, "-i", fd, "--output-json", j], capture_output=True, text=True)
        if p.returncode != 0:
            die(f"virt-fw-vars cannot read {fd}: {p.stderr.strip()[-300:]}")
        with open(j) as f:
            return {(v["name"], v["guid"]): v for v in json.load(f)["variables"]}


def load_json(path):
    with open(path) as f:
        return {(v["name"], v["guid"]): v for v in json.load(f)["variables"]}


def drift_lines(declared_fd, carried_json, run_fd):
    want = read_vars(declared_fd)
    want.update(load_json(carried_json))
    have = read_vars(run_fd)
    vendors = {g for (_, g) in load_json(carried_json)}
    lines = []
    for k, v in sorted(want.items()):
        if k[0] == "BootOrder":
            continue  # the firmware appends its own entries after the declared ones
        h = have.get(k)
        if h is None:
            lines.append(f"{k[0]} ({k[1]}) is gone")
        elif h["data"] != v["data"] or h["attr"] != v["attr"]:
            lines.append(f"{k[0]} ({k[1]}) changed")
    for k in sorted(have):
        if k not in want and (k[1] in vendors or k in SECURE_BOOT_KEYS):
            lines.append(f"{k[0]} ({k[1]}) is new")
    return lines


def cmd_install(a):
    os.makedirs(a.tpm_dir, exist_ok=True)
    if os.path.exists(a.nvram) and not a.force:
        lines = drift_lines(a.declared, a.carried, a.nvram)
        if lines and a.keep_on_drift:
            print(f"KEPT: {a.nvram} and {a.tpm_dir} drifted from the declaration and the carried secret ({'; '.join(lines)}): the VM starts on its own last "
                  "state; capture it again (nixvm-uefi-tpm capture, sops set)", file=sys.stderr)
            sys.exit(3)
        if lines:
            die(f"{a.nvram} drifted from the declaration and the carried secret: " + "; ".join(lines)
                + ". Capture it again (nixvm-uefi-tpm capture, sops set) or start over with --force")
    d = os.path.dirname(os.path.abspath(a.nvram))
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".nvram-")
    os.close(fd)
    try:
        shutil.copyfile(a.declared, tmp)
        p = subprocess.run([VIRT_FW_VARS, "--inplace", tmp, "--set-json", a.carried], capture_output=True, text=True)
        if p.returncode != 0:
            die(f"virt-fw-vars: {p.stderr.strip()[-300:]}")
        os.chmod(tmp, 0o600)
        os.replace(tmp, a.nvram)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)
    with open(a.tpm_state, "rb") as f:
        state = base64.b64decode(f.read().strip(), validate=True)
    for n in os.listdir(a.tpm_dir):
        if n != ".lock":
            os.unlink(os.path.join(a.tpm_dir, n))  # a volatile state of an earlier run belongs to that run
    t = os.path.join(a.tpm_dir, ".tpm2-00.permall.new")
    with open(os.open(t, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:
        f.write(state)
    os.replace(t, os.path.join(a.tpm_dir, "tpm2-00.permall"))
    print(f"installed {a.nvram} and {a.tpm_dir} from the declaration and the carried state")


def cmd_drift(a):
    lines = drift_lines(a.declared, a.carried, a.nvram)
    for l in lines:
        print(l)
    sys.exit(1 if lines else 0)


def cmd_capture(a):
    if sys.stdout.isatty():
        die("capture prints a secret: pipe it into `sops set --value-stdin`")
    have = read_vars(a.nvram)
    vendors = {g.lower() for g in a.vendor}
    out = [v for (n, g), v in sorted(have.items()) if g.lower() in vendors]
    json.dump({"version": 2, "variables": out}, sys.stdout)


def main():
    ap = argparse.ArgumentParser(prog="nixvm-uefi-tpm")
    sub = ap.add_subparsers(dest="verb", required=True)
    r = sub.add_parser("render")
    r.add_argument("decl")
    i = sub.add_parser("install")
    for n in ("--declared", "--carried", "--tpm-state", "--nvram", "--tpm-dir"):
        i.add_argument(n, required=True)
    g = i.add_mutually_exclusive_group()
    g.add_argument("--force", action="store_true")
    g.add_argument("--keep-on-drift", action="store_true")
    d = sub.add_parser("drift")
    for n in ("--declared", "--carried", "--nvram"):
        d.add_argument(n, required=True)
    c = sub.add_parser("capture")
    c.add_argument("--nvram", required=True)
    c.add_argument("--vendor", action="append", required=True)
    a = ap.parse_args()
    if a.verb == "render":
        with open(a.decl) as f:
            json.dump(render(json.load(f)), sys.stdout, indent=1)
    elif a.verb == "install":
        cmd_install(a)
    elif a.verb == "drift":
        cmd_drift(a)
    else:
        cmd_capture(a)


if __name__ == "__main__":
    main()
