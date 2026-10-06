# SPDX-License-Identifier: MIT OR Apache-2.0
{
  check,
  arch-tools,
  arch-foreign,
  ...
}:
(check "arch-plane/package-lists-never-contain-a-null"
  (
    let
      ps =
        arch-tools.nixvm.host.archPackages
        ++ arch-tools.nixvm.host.aurPackages
        ++ arch-foreign.nixvm.host.archPackages;
    in
    !(builtins.elem null ps)
  )
  "got: ${builtins.toJSON (arch-tools.nixvm.host.archPackages ++ arch-tools.nixvm.host.aurPackages)}"
)
