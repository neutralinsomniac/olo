{
  lib,
  pkgs,
  common,
  withWallpapers ? false,
  withHostBinaries ? false,
  installOpSymlink ? false,
  ghosttyVtLibDir ? null,
  doCheck ? false,
}:

let
  hostArch = pkgs.stdenv.hostPlatform.uname.processor;
  ghosttyTargetDir = "${hostArch}-linux-gnu";
in
common.rustPlatform.buildRustPackage {
  pname = "olo";
  version = "0.1.0";

  inherit (common) src;
  inherit doCheck;
  # cargo-auditable's internal cargo metadata call conflicts with workspace-wide
  # feature unification across smithay and app_server's dep: optional features.
  auditable = false;

  cargoLock = {
    lockFile = ../Cargo.lock;
  };

  nativeBuildInputs = common.commonNativeBuildInputs ++ lib.optionals withHostBinaries [ pkgs.zig ];

  buildInputs = common.runtimeLibs;
  dontUseCmakeConfigure = true;

  env =
    {
      LIBCLANG_PATH = common.libclangPath;
    }
    # Skip building carried static musl host binaries by default so a single-arch
    # Nix build stays fast and avoids cross-compiling four nested targets.
    # Override with withHostBinaries = true to embed them.
    // lib.optionalAttrs (!withHostBinaries) {
      OLO_ARMADAD_SKIP = "1";
      OLO_REX_LINK_SKIP = "1";
      OLO_DISKBACKUP_HOST_SKIP = "1";
      OLO_POOL_HOST_SKIP = "1";
    }
    // lib.optionalAttrs (ghosttyVtLibDir != null) {
      GHOSTTY_VT_LIB_DIR = toString ghosttyVtLibDir;
    };

  postPatch = common.nixosLoginPostPatch;

  preConfigure = ''
    ${common.materializeLfsFile "vendor/deep_filter/models/DeepFilterNet3_onnx.tar.gz"}
    ${common.materializeLfsFile "vendor/deep_filter/models/DeepFilterNet3_ll_onnx.tar.gz"}
    ${common.materializeLfsFile "data/face/yunet.onnx"}
    ${common.materializeLfsFile "data/face/sface.onnx"}
    ${common.materializeLfsFile "data/ocr/text-detection.onnx"}
    ${common.materializeLfsFile "data/ocr/text-recognition.onnx"}
    ${lib.optionalString (ghosttyVtLibDir == null) (
      common.materializeLfsFile "vendor/ghostty-vt/lib/${ghosttyTargetDir}/libghostty-vt.a"
    )}
    ${common.checkLfsFile "vendor/deep_filter/models/DeepFilterNet3_onnx.tar.gz"}
    ${common.checkLfsFile "vendor/deep_filter/models/DeepFilterNet3_ll_onnx.tar.gz"}
    ${lib.optionalString (ghosttyVtLibDir == null) (
      common.checkLfsFile "vendor/ghostty-vt/lib/${ghosttyTargetDir}/libghostty-vt.a"
    )}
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

  # Build the full workspace (all apps, compositor, services, and PAM cdylibs).
  cargoBuildFlags = [ "--workspace" ];

  # Install directly from target/ instead of cargo install so PAM shared
  # libraries, data directories, session entries, and portal descriptors are
  # laid out next to $out/bin (matching olo_xdg::data_dirs() and peer_is_ours()).
  installPhase = ''
    runHook preInstall

    releaseDir="target/${pkgs.stdenv.hostPlatform.rust.rustcTarget}/release"
    if [ ! -d "$releaseDir" ]; then
      releaseDir="target/release"
    fi

    mkdir -p \
      "$out/bin" \
      "$out/lib/security" \
      "$out/share/olo/icons" \
      "$out/share/olo/themes" \
      "$out/share/wayland-sessions" \
      "$out/share/xdg-desktop-portal/portals" \
      "$out/share/dbus-1/system-services" \
      "$out/etc/dbus-1/system.d"

    # Install every olo-* program (skipping the Fedora installer, optional GPL
    # scheduler wrapper, bare workspace rex-link, and retired binaries).
    for b in "$releaseDir"/olo-*; do
      [ -x "$b" ] && [ -f "$b" ] || continue
      name=$(basename "$b")
      case "$name" in
        *.* | olo-installer | olo-scx-lavd | olo-rex-link | olo-suggestions | olo-smart-tile)
          continue
          ;;
      esac
      install -Dm755 "$b" "$out/bin/$name"
    done

    if [ -x "$releaseDir/oa" ] && [ -f "$releaseDir/oa" ]; then
      install -Dm755 "$releaseDir/oa" "$out/bin/oa"
    fi

    # Clipboard command aliases matching macOS (tools/install-session.sh).
    for name in pbcopy pbpaste; do
      if [ -x "$out/bin/olo-$name" ]; then
        ln -s "olo-$name" "$out/bin/$name"
      fi
    done

    ${lib.optionalString installOpSymlink ''
      if [ -x "$out/bin/olo-op" ]; then
        ln -s "olo-op" "$out/bin/op"
      fi
    ''}

    # PAM modules for login keyring unlock and face unlock.
    if [ -f "$releaseDir/libpam_olo_keyring.so" ]; then
      install -Dm755 "$releaseDir/libpam_olo_keyring.so" "$out/lib/security/pam_olo_keyring.so"
    fi
    if [ -f "$releaseDir/libpam_olo_face.so" ]; then
      install -Dm755 "$releaseDir/libpam_olo_face.so" "$out/lib/security/pam_olo_face.so"
    fi

    # Desktop data files (icons, themes, brand, fonts, OCR, face models, words).
    share="$out/share/olo"
    cp -r data/brand data/fonts data/ocr data/face data/words "$share/"
    if [ -d data/icons/svg ]; then
      cp -r data/icons/svg "$share/icons/"
    fi
    if [ -f data/icons/recolour.txt ]; then
      cp data/icons/recolour.txt "$share/icons/"
    fi
    for theme in data/themes/*/; do
      theme=''${theme%/}
      themeName=$(basename "$theme")
      if [ -d "$theme/icons" ]; then
        mkdir -p "$share/themes/$themeName/icons"
        if [ -d "$theme/icons/svg" ]; then
          cp -r "$theme/icons/svg" "$share/themes/$themeName/icons/"
        fi
        if [ -f "$theme/icons/recolour.txt" ]; then
          cp "$theme/icons/recolour.txt" "$share/themes/$themeName/icons/"
        fi
      fi
    done

    ${lib.optionalString withWallpapers ''
      mkdir -p "$share/wallpapers"
      cp data/wallpapers/pack.txt "$share/wallpapers/"
      for sub in 4k ultrawide thumbs tiles; do
        if [ -d "data/wallpapers/$sub" ]; then
          cp -r "data/wallpapers/$sub" "$share/wallpapers/"
        fi
      done
    ''}

    # Wayland session entry for display managers (GDM, SDDM, greetd, olo-login).
    sed \
      -e "s|^Exec=.*|Exec=$out/bin/olo-session|" \
      -e "s|^TryExec=.*|TryExec=$out/bin/olo-session|" \
      data/session/olo.desktop > "$out/share/wayland-sessions/olo.desktop"
    chmod 644 "$out/share/wayland-sessions/olo.desktop"

    # Portal backend descriptors and desktop routing config (matches crates/session/src/graphical.rs).
    cat > "$out/share/xdg-desktop-portal/olo-portals.conf" <<'EOF'
    [preferred]
    default=none
    org.freedesktop.impl.portal.Secret=olo-secrets
    org.freedesktop.impl.portal.Settings=olo
    org.freedesktop.impl.portal.Notification=olo
    org.freedesktop.impl.portal.ScreenCast=olo
    org.freedesktop.impl.portal.RemoteDesktop=olo
    org.freedesktop.impl.portal.Inhibit=olo
    org.freedesktop.impl.portal.Screenshot=olo
    org.freedesktop.impl.portal.Access=olo
    org.freedesktop.impl.portal.Account=olo
    org.freedesktop.impl.portal.FileChooser=olo
    org.freedesktop.impl.portal.AppChooser=olo
    org.freedesktop.impl.portal.Background=olo
    org.freedesktop.impl.portal.Email=olo
    org.freedesktop.impl.portal.Wallpaper=olo
    org.freedesktop.impl.portal.GlobalShortcuts=olo
    org.freedesktop.impl.portal.Print=olo
    org.freedesktop.impl.portal.Lockdown=none
    org.freedesktop.impl.portal.Clipboard=none
    org.freedesktop.impl.portal.InputCapture=none
    org.freedesktop.impl.portal.Usb=none
    org.freedesktop.impl.portal.DynamicLauncher=none
    EOF

    cat > "$out/share/xdg-desktop-portal/portals/olo.portal" <<'EOF'
    [portal]
    DBusName=org.freedesktop.impl.portal.desktop.olo
    Interfaces=org.freedesktop.impl.portal.ScreenCast;org.freedesktop.impl.portal.RemoteDesktop;org.freedesktop.impl.portal.Inhibit;org.freedesktop.impl.portal.Screenshot;org.freedesktop.impl.portal.Access;org.freedesktop.impl.portal.Account;org.freedesktop.impl.portal.FileChooser;org.freedesktop.impl.portal.AppChooser;org.freedesktop.impl.portal.Background;org.freedesktop.impl.portal.Email;org.freedesktop.impl.portal.Wallpaper;org.freedesktop.impl.portal.GlobalShortcuts;org.freedesktop.impl.portal.Print;org.freedesktop.impl.portal.Settings;org.freedesktop.impl.portal.Notification;
    EOF

    cat > "$out/share/xdg-desktop-portal/portals/olo-secrets.portal" <<'EOF'
    [portal]
    DBusName=org.freedesktop.secrets
    Interfaces=org.freedesktop.impl.portal.Secret;
    EOF

    # D-Bus activation and policy for olo-faced (activated when the NixOS faceUnlock module is enabled).
    cat > "$out/share/dbus-1/system-services/org.olo.Face1.service" <<EOF
    [D-BUS Service]
    Name=org.olo.Face1
    Exec=$out/bin/olo-faced serve --models $out/share/olo/face
    User=root
    SystemdService=olo-faced.service
    EOF

    cat > "$out/etc/dbus-1/system.d/org.olo.Face1.conf" <<'EOF'
    <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
     "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
    <busconfig>
      <policy user="root">
        <allow own="org.olo.Face1"/>
      </policy>
      <policy context="default">
        <allow send_destination="org.olo.Face1"/>
      </policy>
    </busconfig>
    EOF

    install -Dm644 LICENSE "$out/share/licenses/olo/LICENSE"

    runHook postInstall
  '';

  postFixup = common.patchElfRpath common.runtimeLibs;

  passthru = {
    providedSessions = [ "olo" ];
  };

  meta = {
    description = "BeOS-inspired Wayland desktop environment";
    homepage = "https://github.com/benmyles/olo";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "olo-session";
  };
}
