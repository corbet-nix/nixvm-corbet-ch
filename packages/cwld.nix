# SPDX-License-Identifier: MIT OR Apache-2.0
# packages/cwld.nix — the workload runtime (`cwld`), built from the crate's forge git source with
# the house Rust packaging approach: `rustPlatform.buildRustPackage` over the committed Cargo.lock.
# `src` comes from a locked, non-flake flake input (flake.nix), so the built revision is pinned in
# flake.lock. The crate's git dependencies (cdct, cdrv) are fetched at the lock file's revisions
# through `allowBuiltinFetchGit`; there is no second hash to keep in step.
{
  lib,
  rustPlatform,
  pkg-config,
  libvirt,
  src,
}:
let
  manifest = lib.importTOML "${src}/Cargo.toml";
in
rustPlatform.buildRustPackage {
  pname = "cwld";
  inherit (manifest.package) version;
  inherit src;

  cargoLock = {
    lockFile = "${src}/Cargo.lock";
    allowBuiltinFetchGit = true;
  };

  # The `clnx` feature links the Linux host drivers (libvirt through the `virt` crate), which is
  # what `cwld follow` executes the conductor's plans with. This package is deployed only on
  # libvirt hosts, so the feature is always on here.
  buildFeatures = [ "clnx" ];
  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ libvirt ];

  # The crate's tests run in its own CI; this build proves the source compiles from its lock file.
  doCheck = false;

  meta = {
    description = "The VM/GPU workload runtime: executes the conductor's plans per class through the OS drivers";
    homepage = "https://git.corbet.ch/corbet-infra/cwld";
    license = lib.licenses.lgpl3Only;
    mainProgram = "cwld";
    platforms = lib.platforms.linux;
  };
}
