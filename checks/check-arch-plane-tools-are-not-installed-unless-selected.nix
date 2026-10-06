# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-host,
  ...
}:
(check "arch-plane/tools-are-not-installed-unless-selected" (
  !(lib.elem "virt-manager" arch-host.nixvm.host.archPackages)
) "got: ${builtins.toJSON arch-host.nixvm.host.archPackages}")
