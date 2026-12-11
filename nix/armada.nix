{
  lib,
  pkgs,
  common,
  withHostBinaries ? false,
  ghosttyVtLibDir ? null,
  doCheck ? false,
}:

let
  hostArch = pkgs.stdenv.hostPlatform.uname.processor;
  ghosttyTargetDir = "${hostArch}-linux-gnu";
in
common.rustPlatform.buildRustPackage {
  pname = "olo-armada";
  version = "0.1.0";

  inherit (common) src;
  inherit doCheck;
  auditable = false;

  cargoLock = {
    lockFile = ../Cargo.lock;
  };

  nativeBuildInputs = common.commonNativeBuildInputs ++ lib.optionals withHostBinaries [ pkgs.zig ];

  buildInputs = common.clientRuntimeLibs;
  dontUseCmakeConfigure = true;

  env =
    {
      LIBCLANG_PATH = common.libclangPath;
      CARGO_RESOLVER_FEATURE_UNIFICATION = "selected";
    }
    // lib.optionalAttrs (!withHostBinaries) {
      OLO_ARMADAD_SKIP = "1";
      OLO_REX_LINK_SKIP = "1";
      OLO_POOL_HOST_SKIP = "1";
    }
    // lib.optionalAttrs (ghosttyVtLibDir != null) {
      GHOSTTY_VT_LIB_DIR = toString ghosttyVtLibDir;
    };

  preConfigure = ''
    ${lib.optionalString (ghosttyVtLibDir == null) ''
      ${common.materializeLfsFile "vendor/ghostty-vt/lib/${ghosttyTargetDir}/libghostty-vt.a"}
      ${common.checkLfsFile "vendor/ghostty-vt/lib/${ghosttyTargetDir}/libghostty-vt.a"}
    ''}
    ${lib.optionalString withHostBinaries ''
      ${common.materializeLfsFile "vendor/ghostty-vt/lib/x86_64-linux-musl/libghostty-vt.a"}
      ${common.materializeLfsFile "vendor/ghostty-vt/lib/aarch64-linux-musl/libghostty-vt.a"}
      ${common.checkLfsFile "vendor/ghostty-vt/lib/x86_64-linux-musl/libghostty-vt.a"}
      ${common.checkLfsFile "vendor/ghostty-vt/lib/aarch64-linux-musl/libghostty-vt.a"}
      export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global-cache"
      export ZIG_LOCAL_CACHE_DIR="$TMPDIR/zig-local-cache"
      mkdir -p "$ZIG_GLOBAL_CACHE_DIR" "$ZIG_LOCAL_CACHE_DIR"
      # Nested musl builds compile C libraries statically via zig cc instead of linking glibc host libs.
      unset AWS_LC_SYS_USE_SYSTEM ZSTD_SYS_USE_PKG_CONFIG LIBSQLITE3_SYS_USE_PKG_CONFIG LIBGIT2_NO_VENDOR LIBZ_SYS_STATIC
    ''}
  '';

  cargoBuildFlags = [
    "-p"
    "olo-armada"
    "--bin"
    "olo-armada"
  ];

  installPhase = ''
    runHook preInstall

    releaseDir="target/${pkgs.stdenv.hostPlatform.rust.rustcTarget}/release"
    if [ ! -d "$releaseDir" ]; then
      releaseDir="target/release"
    fi

    install -Dm755 "$releaseDir/olo-armada" "$out/bin/olo-armada"

    mkdir -p "$out/share/applications" "$out/share/icons/hicolor/scalable/apps"
    if [ -f data/icons/svg/armada.svg ]; then
      install -Dm644 data/icons/svg/armada.svg "$out/share/icons/hicolor/scalable/apps/olo-armada.svg"
    elif [ -f data/icons/svg/olo.svg ]; then
      install -Dm644 data/icons/svg/olo.svg "$out/share/icons/hicolor/scalable/apps/olo-armada.svg"
    fi

    cat > "$out/share/applications/olo-armada.desktop" <<EOF
    [Desktop Entry]
    Name=Olo Agent Armada
    Comment=Desktop client for persistent multi-agent fleets, remote Token Pool, and Agent Screens
    Exec=$out/bin/olo-armada
    Icon=olo-armada
    Type=Application
    Categories=Development;System;
    StartupNotify=true
    EOF

    install -Dm644 LICENSE "$out/share/licenses/olo-armada/LICENSE"

    runHook postInstall
  '';

  postFixup = common.patchElfRpath common.clientRuntimeLibs;

  meta = {
    description = "Olo Agent Armada desktop client for Wayland";
    homepage = "https://github.com/benmyles/olo";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "olo-armada";
  };
}
