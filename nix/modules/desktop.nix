self:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.desktopManager.olo;
  system = pkgs.stdenv.hostPlatform.system;

  # Build Olo's out-of-tree kernel modules against the configured kernel.
  oloKmods = pkgs.callPackage ../kernel-modules.nix {
    kernel = config.boot.kernelPackages.kernel;
  };

  # Bundle selected udev rules into a single derivation for services.udev.packages.
  udevRuleFiles =
    lib.optionals cfg.udev.enable [
      ../../data/udev/70-olo-displays.rules
      ../../data/udev/73-olo-presence.rules
      ../../data/udev/74-olo-security-keys.rules
      ../../data/udev/95-olo-input.rules
    ]
    ++ lib.optional cfg.tuning.slowDisks.enable ../../data/udev/61-olo-slow-disks.rules
    ++ lib.optional cfg.tuning.nvmeScheduler.enable ../../data/udev/62-olo-nvme-scheduler.rules
    ++ lib.optional cfg.tuning.idleGpu.enable ../../data/udev/72-olo-idle-gpu.rules
    ++ lib.optional cfg.tuning.thunderboltUsb.enable ../../data/udev/75-olo-thunderbolt-usb.rules;

  udevRulesPkg = pkgs.runCommand "olo-udev-rules" { } ''
    mkdir -p "$out/lib/udev/rules.d"
    ${lib.concatMapStringsSep "\n" (
      rule: "install -Dm644 ${rule} \"$out/lib/udev/rules.d/${baseNameOf (toString rule)}\""
    ) udevRuleFiles}
    ${lib.optionalString cfg.tuning.gpuFollow.enable ''
      cat > "$out/lib/udev/rules.d/73-olo-gpu-tune.rules" <<'EOF'
      ACTION=="add", SUBSYSTEM=="drm", KERNEL=="card[0-9]*", TAG+="systemd", ENV{SYSTEMD_WANTS}+="olo-gpu-follow.service"
      EOF
    ''}
  '';

  # Helper to wire pam_olo_keyring.so into a PAM service while handling both
  # standard NixOS PAM services (useDefaultRules = true, where pam_unix is
  # 'sufficient') and display manager stacks like sddm/gdm-password
  # (useDefaultRules = false, which substack 'login' at order 10100).
  mkKeyringPamService =
    svc:
    let
      pamCfg = config.security.pam.services.${svc};
      useDefault = pamCfg.useDefaultRules;
    in
    {
      rules = {
        auth =
          if useDefault then
            {
              olo_unix_early = {
                order = pamCfg.rules.auth.unix.order - 20;
                control = "optional";
                modulePath = config.security.pam.pam_unixModulePath;
                settings = {
                  try_first_pass = true;
                  nullok = pamCfg.allowNullPassword;
                };
              };
              olo_keyring = {
                order = pamCfg.rules.auth.unix.order - 10;
                control = "optional";
                modulePath = "${cfg.package}/lib/security/pam_olo_keyring.so";
              };
              unix.settings.try_first_pass = lib.mkDefault true;
            }
          else
            {
              olo_keyring = {
                order = 10200;
                control = "optional";
                modulePath = "${cfg.package}/lib/security/pam_olo_keyring.so";
              };
            };
        session = {
          olo_keyinit = {
            order = if useDefault then pamCfg.rules.session.unix.order + 5 else 10205;
            control = "optional";
            modulePath = "${config.security.pam.package}/lib/security/pam_keyinit.so";
            settings = {
              force = true;
              revoke = true;
            };
          };
          olo_keyring = {
            order = if useDefault then pamCfg.rules.session.unix.order + 10 else 10210;
            control = "optional";
            modulePath = "${cfg.package}/lib/security/pam_olo_keyring.so";
          };
        };
      };
    };

  mkFacePamService = svc: {
    rules.auth.olo_face = {
      order = config.security.pam.services.${svc}.rules.auth.unix.order - 30;
      control = "sufficient";
      modulePath = "${cfg.package}/lib/security/pam_olo_face.so";
    };
  };

  # Resolve usernames or numeric UIDs for /etc/olo/compositor-first.d/<uid>.
  resolveGrantUid =
    entry: if builtins.isInt entry then entry else config.users.users.${entry}.uid or null;

  compositorGrantUids = map resolveGrantUid cfg.compositorHighPriorityUsers;
in
{
  options.services.desktopManager.olo = {
    enable = lib.mkEnableOption "Olo Desktop environment";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${system}.olo;
      defaultText = lib.literalExpression "olo.packages.\${pkgs.stdenv.hostPlatform.system}.olo";
      description = "The Olo Desktop package to install.";
    };

    fonts.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install the fallback font families Olo expects alongside its bundled fonts.";
    };

    portal.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable xdg-desktop-portal with Olo's portal backend descriptors.";
    };

    pipewire.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable PipeWire, WirePlumber, and rtkit defaults for audio and screen capture.";
    };

    polkit.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable polkit for Olo's polkit authentication agent and privileged actions.";
    };

    udev.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Install Olo's core udev rules (USB monitor brightness, HID autosuspend
        prevention, human presence sensor, and FIDO security key access).
      '';
    };

    powerNow.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Install olo-power-now@.service and its polkit rule so holding the power
        button can trigger immediate reboot or poweroff without a password.
      '';
    };

    chime.enable = lib.mkEnableOption "Olo's boot-time start-up chime service (olo-chime)";

    keyringPamServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "gdm-password"
        "sddm"
        "greetd"
      ];
      description = ''
        PAM service names where pam_olo_keyring.so should be added so logging in
        through a non-Olo display manager unlocks Olo's keyring automatically.
        When using services.displayManager.olo, this is handled automatically.
      '';
    };

    compositorHighPriorityUsers = lib.mkOption {
      type = lib.types.listOf (lib.types.either lib.types.str lib.types.int);
      default = [ ];
      example = [ 1000 ];
      description = ''
        Users (by numeric UID or username with an explicit users.users.<name>.uid)
        authorized to receive CAP_SYS_NICE for the Olo compositor via
        /etc/olo/compositor-first.d/<uid> when signing in through olo-login.
      '';
    };

    faceUnlock = {
      enable = lib.mkEnableOption "Olo infrared camera face unlock (olo-faced and pam_olo_face.so)";

      pamServices = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [
          "sudo"
          "polkit-1"
          "olo-lock"
        ];
        description = "PAM services where pam_olo_face.so is added as sufficient auth.";
      };
    };

    tuning = {
      slowDisks.enable = lib.mkEnableOption "16 MB strict dirty-page limit on removable USB and SD disks";
      nvmeScheduler.enable = lib.mkEnableOption "kyber I/O scheduler udev rule for NVMe drives";
      idleGpu.enable = lib.mkEnableOption "PCI runtime power management udev rule for secondary GPUs";
      thunderboltUsb.enable = lib.mkEnableOption "keep Intel Barlow Ridge Thunderbolt 5 USB controllers awake";
      brcmfmac.enable = lib.mkEnableOption "disable MAC randomization during scans on Broadcom brcmfmac Wi-Fi";
      fullPreemption.enable = lib.mkEnableOption "preempt=full kernel boot parameter";
      scheduler.enable = lib.mkEnableOption "scx_lavd sched_ext CPU scheduler via services.scx-loader";
      wifiHeal.enable = lib.mkEnableOption "Olo Wi-Fi and Bluetooth healer service (olo-wifi-heal)";
      gpuFollow.enable = lib.mkEnableOption "Olo GPU and CPU power-profile follower service (olo-gpu-follow)";

      fans = {
        enable = lib.mkEnableOption "ThinkPad fan curve service (olo-fans)";

        profile = lib.mkOption {
          type = lib.types.enum [
            "cool"
            "auto"
          ];
          default = "cool";
          description = "Fan profile written to /etc/olo/fans.";
        };
      };
    };

    kernelModules = {
      bbr3.enable = lib.mkEnableOption "Olo's out-of-tree BBRv3 TCP congestion control kernel module";
      gpuMemory.enable = lib.mkEnableOption "Olo's kernel live patch keeping TTM graphics buffers out of swap";
      gpuPages.enable = lib.mkEnableOption "Olo's kernel module preventing 2 MB Intel xe GPU allocation stalls";
      ecStorm.enable = lib.mkEnableOption "Olo's ACPI embedded-controller event flood guard module";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = lib.all (uid: uid != null) compositorGrantUids;
            message = ''
              services.desktopManager.olo.compositorHighPriorityUsers contains a username
              without an explicit users.users.<name>.uid. Set an explicit uid on that user
              or pass the numeric UID directly.
            '';
          }
        ];

        environment.systemPackages = [ cfg.package ];

        services.displayManager.sessionPackages = [ cfg.package ];

        services.graphical-desktop.enable = lib.mkDefault true;
        hardware.graphics.enable = lib.mkDefault true;

        # olo-lock authenticates against PAM service "olo-lock" before falling
        # back to "password-auth" (which does not exist on NixOS).
        security.pam.services.olo-lock = {
          unixAuth = true;
        };

        environment.etc =
          lib.listToAttrs (
            map (uid: {
              name = "olo/compositor-first.d/${toString uid}";
              value = {
                text = "";
                mode = "0644";
              };
            }) (lib.filter (uid: uid != null) compositorGrantUids)
          )
          // lib.optionalAttrs cfg.tuning.fans.enable {
            "olo/fans" = {
              text = "${cfg.tuning.fans.profile}\n";
              mode = "0644";
            };
          }
          // lib.optionalAttrs cfg.tuning.brcmfmac.enable {
            "NetworkManager/conf.d/80-olo-brcmfmac.conf" = {
              source = ../../data/NetworkManager/80-olo-brcmfmac.conf;
            };
          };
      }

      (lib.mkIf cfg.fonts.enable {
        fonts.packages = with pkgs; [
          dejavu_fonts
          jetbrains-mono
          liberation_ttf
          noto-fonts
          noto-fonts-cjk-sans
          noto-fonts-color-emoji
        ];
      })

      (lib.mkIf cfg.portal.enable {
        xdg.portal = {
          enable = true;
          extraPortals = [ cfg.package ];
          configPackages = lib.mkDefault [ cfg.package ];
        };
      })

      (lib.mkIf cfg.pipewire.enable {
        security.rtkit.enable = lib.mkDefault true;
        services.pipewire = {
          enable = lib.mkDefault true;
          wireplumber.enable = lib.mkDefault true;
        };
      })

      (lib.mkIf cfg.polkit.enable {
        security.polkit.enable = true;
      })

      (lib.mkIf (udevRuleFiles != [ ] || cfg.tuning.gpuFollow.enable) {
        services.udev.packages = [ udevRulesPkg ];
      })

      (lib.mkIf cfg.powerNow.enable {
        security.polkit.extraConfig = builtins.readFile ../../data/polkit/49-olo-power-now.rules;

        systemd.services."olo-power-now@" = {
          description = "Olo: %i at once (the power button held)";
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.systemd}/bin/systemctl --force %i";
          };
        };
      })

      (lib.mkIf cfg.chime.enable {
        systemd.services.olo-chime = {
          description = "Olo's start-up chime";
          wantedBy = [ "sound.target" ];
          after = [ "local-fs.target" ];
          conflicts = [ "shutdown.target" ];
          before = [ "shutdown.target" ];
          unitConfig = {
            DefaultDependencies = false;
            ConditionPathExists = "!/run/olo/chime-played";
          };
          serviceConfig = {
            Type = "exec";
            ExecStart = "${cfg.package}/bin/olo-chime --boot";
            RuntimeMaxSec = 60;
            NoNewPrivileges = true;
            ProtectHome = "read-only";
            ProtectSystem = "full";
            PrivateNetwork = true;
          };
        };
      })

      (lib.mkIf (cfg.keyringPamServices != [ ]) {
        security.pam.services = lib.genAttrs cfg.keyringPamServices mkKeyringPamService;
      })

      (lib.mkIf cfg.faceUnlock.enable {
        services.dbus.packages = [ cfg.package ];

        systemd.services.olo-faced = {
          description = "Olo: face unlock";
          serviceConfig = {
            Type = "dbus";
            BusName = "org.olo.Face1";
            ExecStart = "${cfg.package}/bin/olo-faced serve --models ${cfg.package}/share/olo/face";
            StateDirectory = "olo-face";
            StateDirectoryMode = "0700";
          };
        };

        security.pam.services = lib.genAttrs cfg.faceUnlock.pamServices mkFacePamService;
      })

      (lib.mkIf cfg.tuning.fullPreemption.enable {
        boot.kernelParams = [ "preempt=full" ];
      })

      (lib.mkIf cfg.tuning.scheduler.enable {
        services.scx-loader = {
          enable = true;
          config.default_sched = lib.mkDefault "scx_lavd";
        };
      })

      (lib.mkIf cfg.tuning.fans.enable {
        systemd.services.olo-fans = {
          description = "Olo's fan profile";
          wantedBy = [ "multi-user.target" ];
          unitConfig = {
            ConditionPathExists = "/proc/acpi/ibm/fan";
            StartLimitIntervalSec = 120;
            StartLimitBurst = 3;
          };
          serviceConfig = {
            Type = "simple";
            ExecStart = "${cfg.package}/bin/olo-fans";
            Restart = "on-failure";
            RestartSec = 5;
            RuntimeDirectory = "olo-fans";
            NoNewPrivileges = true;
            ProtectHome = true;
            PrivateNetwork = true;
            PrivateTmp = true;
          };
        };
      })

      (lib.mkIf cfg.tuning.wifiHeal.enable {
        systemd.services.olo-wifi-heal = {
          description = "Olo Wi-Fi and Bluetooth healer";
          wantedBy = [ "multi-user.target" ];
          after = [
            "NetworkManager.service"
            "wpa_supplicant.service"
            "bluetooth.service"
          ];
          serviceConfig = {
            ExecStart = "${cfg.package}/bin/olo-wifi-heal";
            Restart = "on-failure";
            RestartSec = 5;
          };
        };
      })

      (lib.mkIf cfg.tuning.gpuFollow.enable {
        systemd.services.olo-gpu-follow = {
          description = "Olo: processors and GPUs follow the power mode and power supply";
          wantedBy = [ "multi-user.target" ];
          after = [
            "dbus.service"
            "power-profiles-daemon.service"
            "tuned-ppd.service"
          ];
          serviceConfig = {
            ExecStart = "${cfg.package}/bin/olo-gpu-tune follow";
            Restart = "on-failure";
            RestartSec = 10;
          };
        };
      })

      (lib.mkIf cfg.kernelModules.bbr3.enable {
        boot.extraModulePackages = [ oloKmods.bbr3 ];
        boot.kernelModules = [ "tcp_bbr3" ];
        boot.kernel.sysctl."net.ipv4.tcp_congestion_control" = lib.mkDefault "bbr3";
      })

      (lib.mkIf cfg.kernelModules.gpuMemory.enable {
        boot.extraModulePackages = [ oloKmods.gpu-memory ];
        boot.kernelModules = [ "olo_gpu_memory" ];
      })

      (lib.mkIf cfg.kernelModules.gpuPages.enable {
        boot.extraModulePackages = [ oloKmods.gpu-pages ];
        boot.kernelModules = [ "olo_gpu_pages" ];
      })

      (lib.mkIf cfg.kernelModules.ecStorm.enable {
        boot.extraModulePackages = [ oloKmods.ec-storm ];
        boot.kernelModules = [ "olo_ec_storm" ];
      })
    ]
  );
}
