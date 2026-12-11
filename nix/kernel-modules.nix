{
  lib,
  stdenv,
  kernel,
}:

let
  mkOloKernelModule =
    {
      pname,
      subdir,
      description,
      license ? lib.licenses.gpl2Only,
    }:
    stdenv.mkDerivation {
      inherit pname;
      version = "0.1.0-${kernel.version}";

      src = ../kernel + "/${subdir}";

      nativeBuildInputs = kernel.moduleBuildDependencies;

      makeFlags = kernel.commonMakeFlags ++ [
        "KDIR=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
      ];

      buildPhase = ''
        runHook preBuild
        make -C "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build" \
          M="$PWD" \
          ''${makeFlags[@]} \
          modules
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        make -C "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build" \
          M="$PWD" \
          INSTALL_MOD_PATH="$out" \
          INSTALL_MOD_DIR=extra/olo \
          ''${makeFlags[@]} \
          modules_install
        runHook postInstall
      '';

      meta = {
        inherit description license;
        homepage = "https://github.com/benmyles/olo";
        platforms = [
          "x86_64-linux"
          "aarch64-linux"
        ];
      };
    };
in
{
  bbr3 = mkOloKernelModule {
    pname = "olo-kmod-bbr3";
    subdir = "bbr3";
    description = "BBRv3 TCP congestion control kernel module carried by Olo";
    license = with lib.licenses; [
      gpl2Only
      bsd3
    ];
  };

  gpu-memory = mkOloKernelModule {
    pname = "olo-kmod-gpu-memory";
    subdir = "gpu-memory";
    description = "Kernel live patch keeping TTM graphics memory out of swap";
  };

  gpu-pages = mkOloKernelModule {
    pname = "olo-kmod-gpu-pages";
    subdir = "gpu-pages";
    description = "Kernel module preventing direct reclaim stalls on 2 MB Intel xe GPU buffers";
  };

  ec-storm = mkOloKernelModule {
    pname = "olo-kmod-ec-storm";
    subdir = "ec-storm";
    description = "Kernel guard limiting repeated ACPI embedded-controller events";
  };
}
