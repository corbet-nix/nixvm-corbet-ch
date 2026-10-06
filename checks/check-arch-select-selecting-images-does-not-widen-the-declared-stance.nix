# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  evalNixos,
  qemuOf,
  targetListOf,
  expectedNativeTargets,
  ...
}:
(check "arch-select/selecting-images-does-not-widen-the-declared-stance"
  (
    let
      cfg = evalNixos [
        {
          nixvm.host = {
            enable = true;
            bridge = "examplebr0";
            tools = [ "images" ];
          };
        }
      ];
    in
    (qemuOf cfg).pname == "qemu-host-cpu-only"
    && targetListOf cfg == [ "--target-list=${lib.concatStringsSep "," expectedNativeTargets}" ]
  )
  "a tool's own closure may contain another qemu; the one libvirtd EXECS must still be the host-cpu-only build"
)
