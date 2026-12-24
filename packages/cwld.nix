# SPDX-License-Identifier: MIT OR Apache-2.0
# packages/cwld.nix: the workload runtime (`cwld`) with the Linux host drivers (feature `clnx`: `cwld follow`, `cwld reconcile`), the released glibc build of the
# chqv repository, fetched by version and checksum. Nothing is compiled here: the release is built once, when it is shipped (`ccid release` in
# corbet-infra/chqv), and this file only names it.
#
# The file is dynamic (glibc and libvirt.so.0), so the loader and the libraries it names are fitted to this store by autoPatchelf, the one change made to it.
# This package is deployed only on libvirt hosts.
#
# TO MOVE TO A NEW RELEASE: change `version` and `hash` together. A hash is the release's SHA256SUMS line for the asset, as SRI:
# `nix hash convert --hash-algo sha256 --to sri <hex>`.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  libvirt,
}:
let
  version = "0.1.0";
in
stdenv.mkDerivation {
  pname = "cwld";
  inherit version;

  src = fetchurl {
    url = "https://git.corbet.ch/api/packages/corbet-infra/generic/cwld/${version}/cwld-clnx-v${version}-x86_64-unknown-linux-gnu";
    hash = "sha256-tPeBA1Rh5FKBL7wakcwkufON0GzxS3XTCulwgoVU548=";
  };

  dontUnpack = true;
  dontBuild = true;
  dontStrip = true;

  nativeBuildInputs = [ autoPatchelfHook ];
  # libvirt.so.0, and the C runtime libraries the file names (libgcc_s)
  buildInputs = [
    libvirt
    stdenv.cc.cc.lib
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 $src $out/bin/cwld
    runHook postInstall
  '';

  meta = {
    description = "The VM/GPU workload runtime: executes the conductor's plans per class through the OS drivers";
    homepage = "https://git.corbet.ch/corbet-infra/chqv";
    license = lib.licenses.lgpl3Only;
    mainProgram = "cwld";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
