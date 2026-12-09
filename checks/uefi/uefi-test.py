# SPDX-License-Identifier: MIT OR Apache-2.0
# nixvm-uefi-tpm RUN against a real edk2 variable store (nixpkgs' OVMF): render -> declared store -> install from a carried secret -> no drift; the guest
# changes a carried variable -> drift, install refuses, --force starts over; capture refuses a terminal. Run by the flake check `uefi-tpm-tool`:
#   python3 uefi-test.py <nixvm-uefi-tpm> <virt-fw-vars> <empty edk2 store>
import base64
import json
import os
import subprocess
import sys
import tempfile

TOOL, VFV, TEMPLATE = sys.argv[1:4]
fail = 0
VENDOR = "11111111-2222-4333-8444-555555555555"


def check(cond, what):
    global fail
    if not cond:
        print(f"FAIL: {what}")
        fail = 1


def run(*a, **kw):
    return subprocess.run(list(a), capture_output=True, text=True, **kw)


t = tempfile.mkdtemp()
decl = {"boot": [{"number": 3, "title": "Example Boot Manager", "partition": {"number": 1, "start": 2048, "size": 131072, "guid": "0a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d"},
                  "path": "\\EFI\\Example\\boot.efi", "optionalData": "00ff"}], "bootOrder": [3]}
with open(f"{t}/decl.json", "w") as f:
    json.dump(decl, f)
p = run(TOOL, "render", f"{t}/decl.json")
check(p.returncode == 0, f"render: {p.stderr}")
with open(f"{t}/vars.json", "w") as f:
    f.write(p.stdout)
p = run(VFV, "-i", TEMPLATE, "--set-json", f"{t}/vars.json", "-o", f"{t}/declared.fd")
check(p.returncode == 0, f"the declared store builds: {p.stderr}")
p = run(VFV, "-i", f"{t}/declared.fd", "--print")
check('title="Example Boot Manager"' in p.stdout and "\\EFI\\Example\\boot.efi" in p.stdout and "boot order: 0003" in p.stdout,
      f"the firmware's own reader sees the declared entry and order:\n{p.stdout}")

carried = {"version": 2, "variables": [{"name": "GuestKey", "guid": VENDOR, "attr": 3, "data": "aa" * 32}]}
with open(f"{t}/carried.json", "w") as f:
    json.dump(carried, f)
with open(f"{t}/tpm.b64", "w") as f:
    f.write(base64.b64encode(b"tpm state bytes").decode())
os.makedirs(f"{t}/tpm")
with open(f"{t}/tpm/tpm2-00.volatilestate", "w") as f:
    f.write("of an earlier run")
inst = [TOOL, "install", "--declared", f"{t}/declared.fd", "--carried", f"{t}/carried.json", "--tpm-state", f"{t}/tpm.b64", "--nvram", f"{t}/VARS.fd", "--tpm-dir", f"{t}/tpm"]
p = run(*inst)
check(p.returncode == 0, f"install: {p.stderr}")
check(sorted(os.listdir(f"{t}/tpm")) == ["tpm2-00.permall"] and open(f"{t}/tpm/tpm2-00.permall", "rb").read() == b"tpm state bytes",
      "install: the TPM directory holds only the carried state")
check(oct(os.stat(f"{t}/VARS.fd").st_mode & 0o777) == "0o600", "install: the store is 0600")
drift = [TOOL, "drift", "--declared", f"{t}/declared.fd", "--carried", f"{t}/carried.json", "--nvram", f"{t}/VARS.fd"]
p = run(*drift)
check(p.returncode == 0 and p.stdout == "", f"no drift right after install: {p.stdout}")

# the guest changes its carried variable and writes a new one under the same vendor
changed = {"version": 2, "variables": [{"name": "GuestKey", "guid": VENDOR, "attr": 3, "data": "bb" * 32},
                                       {"name": "GuestNew", "guid": VENDOR, "attr": 3, "data": "01"}]}
with open(f"{t}/changed.json", "w") as f:
    json.dump(changed, f)
run(VFV, "--inplace", f"{t}/VARS.fd", "--set-json", f"{t}/changed.json")
p = run(*drift)
check(p.returncode == 1 and "GuestKey" in p.stdout and "changed" in p.stdout and "GuestNew" in p.stdout and "is new" in p.stdout, f"drift: {p.stdout}")
before = open(f"{t}/VARS.fd", "rb").read()
p = run(*inst)
check(p.returncode == 1 and "REFUSED" in p.stderr and open(f"{t}/VARS.fd", "rb").read() == before, f"install refuses over a drifted store: {p.stderr}")
p = run(*inst, "--keep-on-drift")
check(p.returncode == 3 and "KEPT" in p.stderr and open(f"{t}/VARS.fd", "rb").read() == before, f"install --keep-on-drift keeps the drifted store: {p.stderr}")
p = run(*inst, "--force")
check(p.returncode == 0 and run(*drift).returncode == 0, f"install --force starts over: {p.stderr}")

p = run(TOOL, "capture", "--nvram", f"{t}/VARS.fd", "--vendor", VENDOR)
check(p.returncode == 0 and json.loads(p.stdout)["variables"] == carried["variables"], f"capture: the carried variables ({p.stdout[:200]})")

print("uefi-tpm tool:", "FAIL" if fail else "all checks pass")
sys.exit(fail)
