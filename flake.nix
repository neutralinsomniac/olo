{
  description = "Olo: BeOS-inspired Wayland desktop, Agent Armada, and NixOS modules";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      rust-overlay,
    }:
    let
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      forAllSystems =
        f:
        nixpkgs.lib.genAttrs supportedSystems (
          system:
          let
            pkgs = import nixpkgs {
              inherit system;
              overlays = [ rust-overlay.overlays.default ];
            };
            rustToolchain = pkgs.rust-bin.fromRustupToolchainFile ./rust-toolchain.toml;
            devRustToolchain = rustToolchain.override {
              extensions = [
                "rustfmt"
                "clippy"
                "rust-src"
                "rust-analyzer"
              ];
            };
            common = import ./nix/common.nix {
              inherit self pkgs rustToolchain;
              lib = pkgs.lib;
            };
          in
          f {
            inherit
              system
              pkgs
              rustToolchain
              devRustToolchain
              common
              ;
          }
        );

      mkPackages =
        {
          pkgs,
          common,
          ...
        }:
        rec {
          olo = pkgs.callPackage ./nix/package.nix { inherit common; };
          olo-minimal = olo.override {
            withWallpapers = false;
            withHostBinaries = false;
          };
          olo-armada = pkgs.callPackage ./nix/armada.nix { inherit common; };
          olo-armadad = pkgs.callPackage ./nix/armadad.nix { inherit common; };
          olo-pool-host = pkgs.callPackage ./nix/pool-host.nix { inherit common; };
          default = olo;
        };
    in
    {
      overlays.default =
        final: prev:
        let
          pkgsWithRust = if final ? rust-bin then final else final.extend rust-overlay.overlays.default;
          rustToolchain = pkgsWithRust.rust-bin.fromRustupToolchainFile ./rust-toolchain.toml;
          common = import ./nix/common.nix {
            inherit self rustToolchain;
            pkgs = final;
            lib = final.lib;
          };
          pkgsSet = mkPackages {
            pkgs = final;
            inherit common;
          };
        in
        {
          inherit (pkgsSet)
            olo
            olo-minimal
            olo-armada
            olo-armadad
            olo-pool-host
            ;
          oloKernelModulesFor =
            kernel:
            final.callPackage ./nix/kernel-modules.nix {
              inherit kernel;
            };
        };

      packages = forAllSystems mkPackages;

      devShells = forAllSystems (
        {
          pkgs,
          devRustToolchain,
          common,
          ...
        }:
        {
          default = import ./nix/devshell.nix {
            inherit pkgs common;
            lib = pkgs.lib;
            rustToolchain = devRustToolchain;
          };
        }
      );

      nixosModules = {
        default = import ./nix/modules/default.nix self;
        desktop = import ./nix/modules/desktop.nix self;
        login = import ./nix/modules/login.nix self;
        armada = import ./nix/modules/armada.nix self;
        armadad = import ./nix/modules/armadad.nix self;
        pool-host = import ./nix/modules/pool-host.nix self;
      };

      checks = forAllSystems (
        { system, ... }:
        import ./nix/checks.nix {
          inherit self nixpkgs system;
        }
      );

      formatter = forAllSystems ({ pkgs, ... }: pkgs.nixfmt-tree);
    };
}
