# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-pool-zvol,
  ...
}:
(check "arch-plane/pool-units-use-the-distro-virsh"
  (
    let
      script = arch-pool-zvol.systemd.services."nixvm-pool-on-zvol-apply".script;
    in
    lib.hasInfix "/usr/bin/virsh pool-define-as" script && !(lib.hasInfix "/nix/store" script)
  )
  "a nix-provided virsh here would be a second libvirt client talking to the distro daemon over a socket path the two builds need not agree on. got: ${
    arch-pool-zvol.systemd.services."nixvm-pool-on-zvol-apply".script
  }"
)

# The zvol/nossd gotcha has no `fileSystems` to check against on this plane. Warning is the
# honest outcome; asserting would claim a check that did not happen, and staying silent would
# let the hazard through unmentioned on the plane where nobody can check it automatically.
