{
  lib,
  pkgs,
  rustToolchain,
  common,
}:

let
  pythonWithPillow = pkgs.python3.withPackages (ps: [ ps.pillow ]);
in
pkgs.mkShell {
  name = "olo-dev";

  packages = [
    rustToolchain
    pythonWithPillow
  ]
  ++ common.commonNativeBuildInputs
  ++ common.runtimeLibs
  ++ (with pkgs; [
    bubblewrap
    git
    git-lfs
    passt
    zig
  ]);

  LIBCLANG_PATH = common.libclangPath;
  LD_LIBRARY_PATH = lib.makeLibraryPath common.runtimeLibs;
  PKG_CONFIG_PATH = lib.makeSearchPathOutput "dev" "lib/pkgconfig" common.runtimeLibs;

  shellHook = ''
    if [ -f vendor/deep_filter/models/DeepFilterNet3_onnx.tar.gz ] \
      && head -c 42 vendor/deep_filter/models/DeepFilterNet3_onnx.tar.gz | grep -q '^version https://git-lfs\.github\.com/spec/v1'; then
      echo "olo-dev: Git LFS files are not pulled yet. Run 'git lfs install --local && git lfs pull' before building." >&2
    fi
  '';
}
