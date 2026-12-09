# SPDX-License-Identifier: MIT OR Apache-2.0
# nixvm-uefi-tpm: a VM's UEFI variable store and TPM state as VM configuration (see the header of nixvm-uefi-tpm.py), and `vars`, the build of a
# declared variable store: the firmware's own empty store (the template of the code the domain boots) with the declared boot entries set.
{
  lib,
  writeShellApplication,
  runCommand,
  writeText,
  python3,
  python3Packages,
}:
let
  tool = writeShellApplication {
    name = "nixvm-uefi-tpm";
    runtimeInputs = [ python3Packages.virt-firmware ];
    text = ''exec ${python3}/bin/python3 -I ${./nixvm-uefi-tpm.py} "$@"'';
  };
in
tool
// {
  # vars { name; template = <the firmware's empty store>; uefi = { boot = [ ... ]; bootOrder = [ ... ]; }; } -> the declared store (no secret in it)
  vars =
    {
      name,
      template,
      uefi,
    }:
    runCommand "${name}-uefi-vars.fd" { nativeBuildInputs = [ tool python3Packages.virt-firmware ]; } ''
      nixvm-uefi-tpm render ${
        writeText "${name}-uefi.json" (builtins.toJSON (lib.filterAttrs (n: _: lib.elem n [ "boot" "bootOrder" ]) uefi))
      } > vars.json
      virt-fw-vars -i ${template} --set-json vars.json -o $out
    '';
}
