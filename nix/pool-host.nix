{
  lib,
  pkgs,
  common,
  doCheck ? false,
}:

common.rustPlatform.buildRustPackage {
  pname = "olo-pool-host";
  version = "0.1.0";

  inherit (common) src;
  inherit doCheck;
  auditable = false;

  cargoLock = {
    lockFile = ../Cargo.lock;
  };

  nativeBuildInputs = with pkgs; [
    cmake
    gnumake
    mold
    nasm
    perl
    pkg-config
  ];

  buildInputs = with pkgs; [
    aws-lc
    zlib
    zstd
  ];
  dontUseCmakeConfigure = true;

  CARGO_RESOLVER_FEATURE_UNIFICATION = "selected";

  cargoBuildFlags = [
    "-p"
    "olo-token-pool"
    "--no-default-features"
    "--bin"
    "olo-pool-host"
  ];

  installPhase = ''
    runHook preInstall

    releaseDir="target/${pkgs.stdenv.hostPlatform.rust.rustcTarget}/release"
    if [ ! -d "$releaseDir" ]; then
      releaseDir="target/release"
    fi

    install -Dm755 "$releaseDir/olo-pool-host" "$out/bin/olo-pool-host"
    install -Dm644 LICENSE "$out/share/licenses/olo-pool-host/LICENSE"

    runHook postInstall
  '';

  meta = {
    description = "Olo Token Pool host daemon for Claude Code and Codex accounts";
    homepage = "https://github.com/benmyles/olo";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "olo-pool-host";
  };
}
