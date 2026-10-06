# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  resolve,
  check,
  ...
}:
(check "resolve/uri-rules-reject-a-quote-and-a-newline" (
  resolve.uriOk "qemu+ssh://root@h/system"
  && !(resolve.uriOk ''qemu+ssh://root@h"/system'')
  && !(resolve.uriOk "qemu+ssh://root@h/system\nuri_default = \"x\"")
) "either character would end the entry early and change what the generated file means")

# ══ THE ANTI-SHADOWING INVARIANT, ON THE REAL CATALOGUE AND THE REAL HOSTS ════════════════
#
# The fixture-driven `resolve/*` checks above prove the arithmetic. These prove it about what
# is actually declared -- which is the claim that matters, and the one that a future
# catalogue edit could break without touching a single line of resolution code.

# The headline: on an Arch host, NOTHING comes from nixpkgs. Every selected entry has a live
# pacman source, so the system-manager backend installs an empty list -- checked through the
# real backend, not by reading the catalogue back.
