self:
{
  config,
  lib,
  pkgs,
  utils,
  ...
}:

let
  cfg = config.services.displayManager.olo;
  system = pkgs.stdenv.hostPlatform.system;
  desktops = config.services.displayManager.sessionData.desktops;
in
{
  options.services.displayManager.olo = {
    enable = lib.mkEnableOption "Olo's native Wayland display manager (olo-login and olo-greeter)";

    package = lib.mkOption {
      type = lib.types.package;
      default =
        if (config.services.desktopManager.olo.enable or false) then
          config.services.desktopManager.olo.package
        else
          self.packages.${system}.olo;
      defaultText = lib.literalExpression "config.services.desktopManager.olo.package";
      description = "The Olo package providing olo-login, olo-greeter, olo-session, and pam_olo_keyring.so.";
    };

    vt = lib.mkOption {
      type = lib.types.ints.positive;
      default = 1;
      description = "Virtual terminal number used by olo-login.";
    };

    unlockKeyring = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Unlock Olo's keyring via pam_olo_keyring.so when signing in with a password.";
    };

    fallbackDisplayManagers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "gdm.service"
        "sddm.service"
      ];
      description = ''
        Systemd display manager units passed to OnFailure if olo-login cannot
        show its greeter three times in a row.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !config.services.displayManager.autoLogin.enable;
        message = "services.displayManager.olo does not support autoLogin (a typed password is required to unlock Olo's keyring).";
      }
    ];

    hardware.graphics.enable = lib.mkDefault true;

    users.groups.olo-greeter = { };
    users.users.olo-greeter = {
      description = "Olo's login screen";
      isSystemUser = true;
      group = "olo-greeter";
      home = "/var/lib/olo-greeter";
      homeMode = "0750";
      createHome = true;
      extraGroups = [
        "video"
        "render"
        "input"
      ];
    };

    systemd.tmpfiles.settings.olo-login = {
      "/var/lib/olo-greeter".d = {
        user = "olo-greeter";
        group = "olo-greeter";
        mode = "0750";
      };
      "/run/olo-login".d = {
        user = "root";
        group = "root";
        mode = "0755";
      };
    };

    # Password login PAM stack. olo-login only accepts passwords so
    # pam_olo_keyring.so can derive the login key for olo-secrets.
    security.pam.services.olo-login = {
      unixAuth = true;
      fprintAuth = false;
      startSession = true;
      rules = lib.mkIf cfg.unlockKeyring {
        auth = {
          olo_unix_early = {
            order = config.security.pam.services.olo-login.rules.auth.unix.order - 20;
            control = "optional";
            modulePath = config.security.pam.pam_unixModulePath;
            settings = {
              try_first_pass = true;
              nullok = config.security.pam.services.olo-login.allowNullPassword;
            };
          };
          olo_keyring = {
            order = config.security.pam.services.olo-login.rules.auth.unix.order - 10;
            control = "optional";
            modulePath = "${cfg.package}/lib/security/pam_olo_keyring.so";
          };
          unix.settings.try_first_pass = lib.mkDefault true;
        };
        session = {
          olo_keyinit = {
            order = config.security.pam.services.olo-login.rules.session.unix.order + 5;
            control = "optional";
            modulePath = "${config.security.pam.package}/lib/security/pam_keyinit.so";
            settings = {
              force = true;
              revoke = true;
            };
          };
          olo_keyring = {
            order = config.security.pam.services.olo-login.rules.session.unix.order + 10;
            control = "optional";
            modulePath = "${cfg.package}/lib/security/pam_olo_keyring.so";
          };
        };
      };
    };

    # Passwordless PAM stack strictly restricted to the olo-greeter system user.
    security.pam.services.olo-login-greeter = {
      useDefaultRules = false;
      rules = {
        auth = utils.pam.autoOrderRules [
          {
            name = "olo-greeter-user";
            control = "required";
            modulePath = "${config.security.pam.package}/lib/security/pam_succeed_if.so";
            settings = {
              audit = true;
              quiet_success = true;
            };
            args = [
              "user"
              "ingroup"
              "olo-greeter"
            ];
          }
          {
            name = "env";
            control = "required";
            modulePath = "${config.security.pam.package}/lib/security/pam_env.so";
            settings = {
              conffile = "/etc/pam/environment";
              readenv = 0;
            };
          }
          {
            name = "permit";
            control = "required";
            modulePath = "${config.security.pam.package}/lib/security/pam_permit.so";
          }
        ];

        account = utils.pam.autoOrderRules [
          {
            name = "olo-greeter-user";
            control = "required";
            modulePath = "${config.security.pam.package}/lib/security/pam_succeed_if.so";
            settings = {
              audit = true;
              quiet_success = true;
            };
            args = [
              "user"
              "ingroup"
              "olo-greeter"
            ];
          }
          {
            name = "permit";
            control = "required";
            modulePath = "${config.security.pam.package}/lib/security/pam_permit.so";
          }
        ];

        password = utils.pam.autoOrderRules [
          {
            name = "deny";
            control = "required";
            modulePath = "${config.security.pam.package}/lib/security/pam_deny.so";
          }
        ];

        session = utils.pam.autoOrderRules [
          {
            name = "env";
            control = "required";
            modulePath = "${config.security.pam.package}/lib/security/pam_env.so";
            settings = {
              conffile = "/etc/pam/environment";
              readenv = 0;
            };
          }
          {
            name = "keyinit";
            control = "optional";
            modulePath = "${config.security.pam.package}/lib/security/pam_keyinit.so";
            settings = {
              force = true;
              revoke = true;
            };
          }
          {
            name = "systemd";
            control = "optional";
            modulePath = "${config.systemd.package}/lib/security/pam_systemd.so";
          }
          {
            name = "permit";
            control = "optional";
            modulePath = "${config.security.pam.package}/lib/security/pam_permit.so";
          }
        ];
      };
    };

    services.displayManager = {
      enable = true;
      generic = {
        enable = true;
        execCmd = "exec ${cfg.package}/bin/olo-login --daemon --programs ${cfg.package}/bin --vt ${toString cfg.vt}";
      };
    };

    systemd.services.display-manager = {
      description = "Olo's login screen";
      conflicts = [
        "getty@tty${toString cfg.vt}.service"
        "kmsconvt@tty${toString cfg.vt}.service"
        "plymouth-quit.service"
      ];
      after = [
        "getty@tty${toString cfg.vt}.service"
        "kmsconvt@tty${toString cfg.vt}.service"
        "plymouth-quit.service"
        "plymouth-start.service"
        "systemd-user-sessions.service"
      ];
      onFailure = cfg.fallbackDisplayManagers;
      environment = {
        OLO_WAYLAND_SESSIONS_DIR = "${desktops}/share/wayland-sessions";
      };
      serviceConfig = {
        KillMode = "mixed";
        Restart = "always";
        RestartPreventExitStatus = 75;
        IgnoreSIGPIPE = false;
        KeyringMode = "shared";
      };
      restartIfChanged = false;
    };
  };
}
