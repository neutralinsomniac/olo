{
  lib,
  pkgs,
  common,
  ghosttyVtLibDir ? null,
  doCheck ? false,
}:

let
  hostArch = pkgs.stdenv.hostPlatform.uname.processor;
  ghosttyTargetDir = "${hostArch}-linux-gnu";
in
common.rustPlatform.buildRustPackage {
  pname = "olo-armadad";
  version = "0.1.0";

  inherit (common) src;
  inherit doCheck;
  auditable = false;

  cargoLock = {
    lockFile = ../Cargo.lock;
  };

  nativeBuildInputs = with pkgs; [
    clang
    cmake
    gnumake
    m4
    mold
    nasm
    perl
    pkg-config
    python3
  ];

  buildInputs = with pkgs; [
    aws-lc
    sqlite
    zlib
    zstd
  ];
  dontUseCmakeConfigure = true;

  env =
    {
      LIBCLANG_PATH = common.libclangPath;
      CARGO_RESOLVER_FEATURE_UNIFICATION = "selected";
    }
    // lib.optionalAttrs (ghosttyVtLibDir != null) {
      GHOSTTY_VT_LIB_DIR = toString ghosttyVtLibDir;
    };

  preConfigure = ''
    ${lib.optionalString (ghosttyVtLibDir == null) ''
      ${common.materializeLfsFile "vendor/ghostty-vt/lib/${ghosttyTargetDir}/libghostty-vt.a"}
      ${common.checkLfsFile "vendor/ghostty-vt/lib/${ghosttyTargetDir}/libghostty-vt.a"}
    ''}
  '';

  cargoBuildFlags = [
    "-p"
    "olo-armadad"
    "--bin"
    "olo-armadad"
    "--bin"
    "oa"
  ];

  installPhase = ''
    runHook preInstall

    releaseDir="target/${pkgs.stdenv.hostPlatform.rust.rustcTarget}/release"
    if [ ! -d "$releaseDir" ]; then
      releaseDir="target/release"
    fi

    install -Dm755 "$releaseDir/olo-armadad" "$out/bin/olo-armadad"
    install -Dm755 "$releaseDir/oa" "$out/bin/oa"
    install -Dm644 LICENSE "$out/share/licenses/olo-armadad/LICENSE"

    runHook postInstall
  '';

  meta = {
    description = "Olo Agent Armada host daemon (olo-armadad) and CLI (oa)";
    homepage = "https://github.com/benmyles/olo";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "oa";
  };
}
