self:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.olo-armadad;
  system = pkgs.stdenv.hostPlatform.system;

  daemonArgs = [
    "daemon"
    "start"
  ]
  ++ lib.optionals (cfg.stateDir != null) [
    "--state-dir"
    cfg.stateDir
  ]
  ++ lib.optionals (cfg.socketPath != null) [
    "--sock"
    cfg.socketPath
  ]
  ++ cfg.extraArgs;

  execStart = lib.escapeShellArgs ([ "${cfg.package}/bin/olo-armadad" ] ++ daemonArgs);
in
{
  options.services.olo-armadad = {
    enable = lib.mkEnableOption "Olo Agent Armada host daemon (olo-armadad) and oa CLI";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${system}.olo-armadad;
      defaultText = lib.literalExpression "olo.packages.\${pkgs.stdenv.hostPlatform.system}.olo-armadad";
      description = "The olo-armadad package providing olo-armadad and oa.";
    };

    mode = lib.mkOption {
      type = lib.types.enum [
        "user"
        "system"
      ];
      default = "user";
      description = ''
        Run olo-armadad as a systemd user service (default, one daemon per user)
        or as a dedicated system service under services.olo-armadad.user.
      '';
    };

    user = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "alice";
      description = "Account to run olo-armadad as when mode = \"system\".";
    };

    group = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Group to run olo-armadad as when mode = \"system\". Defaults to the user's primary group.";
    };

    stateDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Optional state directory passed to --state-dir.";
    };

    socketPath = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Optional control socket path passed to --sock.";
    };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Extra command-line arguments appended to olo-armadad daemon start.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = cfg.mode != "system" || cfg.user != null;
            message = "services.olo-armadad.user must be set when services.olo-armadad.mode = \"system\".";
          }
        ];

        environment.systemPackages = [ cfg.package ];
      }

      (lib.mkIf (cfg.mode == "user") {
        systemd.user.services.olo-armadad = {
          description = "Olo Agent Armada host daemon";
          wantedBy = [ "default.target" ];
          after = [ "network.target" ];
          serviceConfig = {
            ExecStart = execStart;
            Restart = "on-failure";
            RestartSec = 2;
          };
        };
      })

      (lib.mkIf (cfg.mode == "system") {
        systemd.services.olo-armadad = {
          description = "Olo Agent Armada host daemon";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          serviceConfig = {
            User = cfg.user;
            ExecStart = execStart;
            Restart = "on-failure";
            RestartSec = 2;
          }
          // lib.optionalAttrs (cfg.group != null) {
            Group = cfg.group;
          };
        };
      })
    ]
  );
}
