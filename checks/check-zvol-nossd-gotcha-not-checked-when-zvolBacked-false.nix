# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  check,
  evalNixos,
  render,
  ...
}:
(check "zvol-nossd-gotcha/not-checked-when-zvolBacked-false"
  (
    let
      cfg = evalNixos [
        {
          nixvm.host = {
            enable = true;
            bridge = "examplebr0";
            # zvolBacked left at its false default -- a native ZFS dataset (not a
            # zvol formatted with a foreign filesystem) needs no "nossd" at all,
            # even though this pool's own filesystem is btrfs with no "nossd" set.
            storagePools.native-dataset = {
              path = "/mnt/native-dataset";
            };
          };
          fileSystems."/mnt/native-dataset" = {
            device = "/dev/sdz1";
            fsType = "btrfs";
          };
        }
      ];
    in
    (builtins.tryEval (
      builtins.seq (builtins.unsafeDiscardStringContext cfg.system.build.toplevel.drvPath) true
    )).success
  )
  "a pool with zvolBacked = false (the default) must never be asserted against regardless of its filesystem, but evaluation failed"
)

# ══ THE RESOURCE ENVELOPE: read from nixhost, matched by name ══════════════════
#
# See modules/guests/default.nix's own header, right above `envelopeFor`, for the
# full reasoning and the empirical libvirt finding these checks are built on:
# memory has no safe "render nothing" state (a domain with no <memory> element is
# refused outright by the real libvirt parser), CPU does (a domain with no <vcpu>
# element defines fine, libvirt's own default applies).

# --- absent nixhost: the assertion fires, named, rather than a raw crash --------
