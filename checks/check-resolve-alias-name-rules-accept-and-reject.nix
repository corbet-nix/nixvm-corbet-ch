# SPDX-License-Identifier: MIT OR Apache-2.0
{ resolve, check, ... }:
(check "resolve/alias-name-rules-accept-and-reject" (
  resolve.aliasNameOk "vm-host_2"
  && !(resolve.aliasNameOk "vm host")
  && !(resolve.aliasNameOk "vm.host")
) "libvirt stops reading an alias at the first character outside [a-zA-Z0-9_-]")
