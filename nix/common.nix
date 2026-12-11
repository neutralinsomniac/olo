{
  self,
  lib,
  pkgs,
  rustToolchain,
}:

let
  # Runtime libraries loaded via dlopen or linked dynamically by Olo apps,
  # the compositor, PAM modules, and hardware codecs. Adding them to ELF
  # RUNPATH keeps unwrapped binaries side by side in $out/bin so app_server's
  # peer_is_ours() check (/proc/<pid>/exe parent + filename) keeps working.
  runtimeLibs = with pkgs; [
    alsa-lib
    aws-lc
    bzip2
    elfutils
    fontconfig
    freetype
    harfbuzz
    kmod
    libGL
    (pkgs.libdisplay-info_0_3 or pkgs.libdisplay-info)
    libdrm
    libgbm
    libgit2
    libinput
    libva
    libxkbcommon
    linux-pam
    mesa
    pipewire
    pixman
    seatd
    sqlite
    systemdLibs
    vulkan-loader
    wayland
    xz
    zlib
    zstd
  ];

  # Libraries loaded at runtime by standalone Wayland GUI clients like olo-armada.
  clientRuntimeLibs = with pkgs; [
    aws-lc
    bzip2
    fontconfig
    freetype
    harfbuzz
    kmod
    libGL
    libgit2
    libxkbcommon
    mesa
    sqlite
    vulkan-loader
    wayland
    xz
    zlib
    zstd
  ];

  # Build-time tools shared across workspace builds (matches tools/needs.txt).
  commonNativeBuildInputs = with pkgs; [
    addDriverRunpath
    clang
    cmake
    gnumake
    m4
    mold
    nasm
    patchelf
    perl
    pkg-config
    python3
  ];

  # Source tree for workspace builds, excluding build artifacts and editor/vcs
  # state while keeping Cargo manifests, vendored crates, smithay, data, and
  # skill files included at compile time.
  src = lib.cleanSourceWith {
    src = ../.;
    filter =
      path: type:
      let
        rel = lib.removePrefix (toString ../. + "/") (toString path);
        top = builtins.head (lib.splitString "/" rel);
      in
      !(builtins.elem top [
        ".git"
        ".jj"
        "target"
        "result"
        "website"
      ])
      && !lib.hasPrefix "docs/journal" rel
      && !lib.hasPrefix "docs/img" rel
      && !lib.hasPrefix "result-" top;
  };

  rustPlatform = pkgs.makeRustPlatform {
    cargo = rustToolchain;
    rustc = rustToolchain;
  };

  lfsHashes = import ./lfs-assets.nix;

  # Fetch a required LFS asset directly from GitHub's media CDN using its exact
  # SHA-256 OID. This lets consumers reference the flake without '?lfs=1'
  # (skipping 1.6 GB of wallpapers and 314 MB of docs/journal screenshots).
  fetchLfsObject =
    relPath:
    let
      sha256 = lfsHashes.${relPath} or null;
    in
    if sha256 == null then
      null
    else
      pkgs.fetchurl {
        name = builtins.baseNameOf relPath;
        urls =
          lib.optional (self ? rev)
            "https://media.githubusercontent.com/media/neutralinsomniac/olo/${self.rev}/${relPath}"
          ++ [
            "https://media.githubusercontent.com/media/benmyles/olo/main/${relPath}"
          ];
        inherit sha256;
      };

  # Shell snippet that replaces an unpulled Git LFS pointer with the fetched
  # store file before Cargo runs, leaving already-pulled local files alone.
  materializeLfsFile =
    relPath:
    let
      fetched = fetchLfsObject relPath;
    in
    lib.optionalString (fetched != null) ''
      if [ -f "${relPath}" ] && head -c 42 "${relPath}" | grep -q '^version https://git-lfs\.github\.com/spec/v1'; then
        rm -f "${relPath}"
        cp "${fetched}" "${relPath}"
      fi
    '';

  # Shell snippet that catches any remaining unpulled Git LFS pointer files.
  checkLfsFile = file: ''
    if [ -f "${file}" ] && head -c 42 "${file}" | grep -q '^version https://git-lfs\.github\.com/spec/v1'; then
      echo "error: ${file} is a Git LFS pointer, not the actual file." >&2
      echo "Run 'git lfs pull' in a local checkout, or reference this flake with '?lfs=1'." >&2
      exit 1
    fi
  '';

  # Patch NixOS paths into olo-login and olo-greet so the display manager finds
  # NixOS Wayland sessions and starts user sessions with system paths on PATH.
  nixosLoginPostPatch = ''
    substituteInPlace crates/greet/src/sessions.rs \
      --replace-fail \
        'for dir in ["usr/local/share/wayland-sessions", "usr/share/wayland-sessions"] {' \
        'let mut dirs: Vec<std::path::PathBuf> = std::env::var_os("OLO_WAYLAND_SESSIONS_DIR").map(|v| std::env::split_paths(&v).collect()).unwrap_or_default();
    if root != Path::new("/") { dirs.clear(); }
    for rel in ["run/current-system/sw/share/wayland-sessions", "usr/local/share/wayland-sessions", "usr/share/wayland-sessions"] { dirs.push(root.join(rel)); }
    for dir in dirs {' \
      --replace-fail \
        'let Ok(entries) = std::fs::read_dir(root.join(dir)) else { continue };' \
        'let Ok(entries) = std::fs::read_dir(&dir) else { continue };'

    substituteInPlace apps/login/src/daemon.rs \
      --replace-fail \
        '("PATH".into(), format!("{}:/usr/local/bin:/usr/bin:/bin", self.config.programs.display())),' \
        '("PATH".into(), format!("{}:/run/wrappers/bin:/run/current-system/sw/bin:/usr/local/bin:/usr/bin:/bin", self.config.programs.display())),'

    substituteInPlace apps/login/src/worker.rs \
      --replace-fail \
        '("PATH".into(), "/usr/local/bin:/usr/bin:/bin".into()),' \
        '("PATH".into(), "/run/wrappers/bin:/run/current-system/sw/bin:/usr/local/bin:/usr/bin:/bin".into()),'
  '';

  # Add runtime libraries and /run/opengl-driver/lib to ELF RUNPATH without
  # creating shell wrapper scripts around binaries.
  patchElfRpath = libs: ''
    rpath="${lib.makeLibraryPath libs}"
    for bin in "$out"/bin/*; do
      if [ -f "$bin" ] && [ ! -L "$bin" ] && isELF "$bin"; then
        patchelf --add-rpath "$rpath" "$bin"
        addDriverRunpath "$bin"
      fi
    done
    if [ -d "$out/lib/security" ]; then
      for so in "$out"/lib/security/*.so; do
        if [ -f "$so" ] && [ ! -L "$so" ] && isELF "$so"; then
          patchelf --add-rpath "$rpath" "$so"
        fi
      done
    fi
  '';
in
{
  inherit
    checkLfsFile
    clientRuntimeLibs
    commonNativeBuildInputs
    materializeLfsFile
    nixosLoginPostPatch
    patchElfRpath
    runtimeLibs
    rustPlatform
    src
    ;

  libclangPath = "${pkgs.libclang.lib}/lib";
}
