# SPDX-License-Identifier: MIT OR Apache-2.0
{
  check,
  forceArch,
  arch-host,
  arch-tools,
  arch-foreign,
  arch-remote-only,
  ...
}:
(check "arch-plane/backend-evaluates-cleanly"
  (
    (builtins.tryEval (forceArch arch-host)).success
    && (builtins.tryEval (forceArch arch-tools)).success
    && (builtins.tryEval (forceArch arch-foreign)).success
    && (builtins.tryEval (forceArch arch-remote-only)).success
  )
  "modules/vm-host/arch.nix must evaluate against system-manager's own option surface -- if this fails, it is reaching for an option that plane does not have"
)
