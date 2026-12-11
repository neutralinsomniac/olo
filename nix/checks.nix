{
  self,
  nixpkgs,
  system,
}:

let
  pkgs = nixpkgs.legacyPackages.${system};

  # Evaluate a NixOS configuration using Olo's modules without building the full
  # Rust workspace, verifying module options, assertions, PAM rules, udev rules,
  # and systemd unit definitions.
  evalNixosCheck =
    name: moduleConfig:
    let
      eval = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          self.nixosModules.default
          (
            { lib, ... }:
            {
              boot.loader.grub.enable = false;
              fileSystems."/" = {
                device = "/dev/null";
                fsType = "ext4";
              };
              system.stateVersion = "26.05";
              nixpkgs.hostPlatform = system;

              # Stub packages so module evaluation checks run quickly without
              # compiling the Rust workspace or requiring Git LFS files.
              services.desktopManager.olo.package = lib.mkDefault (
                pkgs.runCommand "olo-stub" { passthru.providedSessions = [ "olo" ]; } ''
                  mkdir -p "$out/bin" "$out/lib/security" "$out/share/wayland-sessions" "$out/share/olo/face"
                  touch "$out/bin/olo-session" "$out/bin/olo-login" "$out/bin/olo-faced" \
                    "$out/bin/olo-chime" "$out/bin/olo-fans" "$out/bin/olo-wifi-heal" "$out/bin/olo-gpu-tune"
                  chmod +x "$out/bin/"*
                  touch "$out/lib/security/pam_olo_keyring.so" "$out/lib/security/pam_olo_face.so"
                  cat > "$out/share/wayland-sessions/olo.desktop" <<'EOF'
                  [Desktop Entry]
                  Name=Olo Desktop
                  Exec=/bin/true
                  Type=Application
                  DesktopNames=Olo;GNOME;
                  EOF
                ''
              );
              programs.olo-armada.package = lib.mkDefault (
                pkgs.runCommand "olo-armada-stub" { } "mkdir -p $out/bin"
              );
              services.olo-armadad.package = lib.mkDefault (
                pkgs.runCommand "olo-armadad-stub" { } "mkdir -p $out/bin"
              );
              services.olo-pool-host.package = lib.mkDefault (
                pkgs.runCommand "olo-pool-host-stub" { } "mkdir -p $out/bin"
              );
            }
          )
          moduleConfig
        ];
      };
      failedAssertions = map (x: x.message) (builtins.filter (x: !x.assertion) eval.config.assertions);
    in
    if failedAssertions != [ ] then
      throw "NixOS check '${name}' failed assertions:\n${builtins.concatStringsSep "\n" failedAssertions}"
    else
      pkgs.runCommand "olo-nixos-check-${name}" { } ''
        mkdir -p "$out"
        # Force evaluation of key generated system configuration attributes.
        echo ${nixpkgs.lib.escapeShellArg (builtins.toJSON (builtins.attrNames eval.config.systemd.services))} > "$out/services.json"
        echo ${nixpkgs.lib.escapeShellArg (builtins.toJSON (builtins.attrNames eval.config.systemd.user.services))} > "$out/user-services.json"
        echo ${nixpkgs.lib.escapeShellArg (builtins.toJSON (builtins.attrNames eval.config.security.pam.services))} > "$out/pam-services.json"
        ${nixpkgs.lib.optionalString (eval.config.security.pam.services ? olo-lock) ''
          echo ${nixpkgs.lib.escapeShellArg eval.config.security.pam.services.olo-lock.text} > "$out/pam-olo-lock"
        ''}
        ${nixpkgs.lib.optionalString (eval.config.security.pam.services ? olo-login) ''
          echo ${nixpkgs.lib.escapeShellArg eval.config.security.pam.services.olo-login.text} > "$out/pam-olo-login"
        ''}
        ${nixpkgs.lib.optionalString (eval.config.security.pam.services ? olo-login-greeter) ''
          echo ${nixpkgs.lib.escapeShellArg eval.config.security.pam.services.olo-login-greeter.text} > "$out/pam-olo-login-greeter"
        ''}
      '';
in
{
  nixos-desktop = evalNixosCheck "desktop" {
    services.desktopManager.olo = {
      enable = true;
      chime.enable = true;
      faceUnlock.enable = true;
      keyringPamServices = [ "gdm-password" ];
      compositorHighPriorityUsers = [ 1000 ];
      tuning = {
        slowDisks.enable = true;
        nvmeScheduler.enable = true;
        idleGpu.enable = true;
        thunderboltUsb.enable = true;
        brcmfmac.enable = true;
        fullPreemption.enable = true;
        scheduler.enable = true;
        wifiHeal.enable = true;
        gpuFollow.enable = true;
        fans = {
          enable = true;
          profile = "cool";
        };
      };
    };
  };

  nixos-login = evalNixosCheck "login" {
    services.desktopManager.olo.enable = true;
    services.displayManager.olo = {
      enable = true;
      vt = 1;
      unlockKeyring = true;
    };
  };

  nixos-host-services = evalNixosCheck "host-services" {
    programs.olo-armada.enable = true;
    services.olo-armadad = {
      enable = true;
      mode = "user";
    };
    services.olo-pool-host.enable = true;
  };

  nixos-armadad-system = evalNixosCheck "armadad-system" {
    users.users.agenthost = {
      isNormalUser = true;
      uid = 1001;
    };
    services.olo-armadad = {
      enable = true;
      mode = "system";
      user = "agenthost";
      stateDir = "/var/lib/olo-armadad";
    };
  };
}
