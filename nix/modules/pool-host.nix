self:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.olo-pool-host;
  system = pkgs.stdenv.hostPlatform.system;
in
{
  options.services.olo-pool-host = {
    enable = lib.mkEnableOption "Olo Token Pool host daemon (olo-pool-host)";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${system}.olo-pool-host;
      defaultText = lib.literalExpression "olo.packages.\${pkgs.stdenv.hostPlatform.system}.olo-pool-host";
      description = "The olo-pool-host package to install.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    # Unit name matches UNIT = "olo-pool.service" in crates/pool/src/bin/olo-pool-host.rs.
    systemd.user.services.olo-pool = {
      description = "Olo Token Pool host daemon";
      wantedBy = [ "default.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      serviceConfig = {
        ExecStart = "${cfg.package}/bin/olo-pool-host serve";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}
