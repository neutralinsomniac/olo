self:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.olo-armada;
  system = pkgs.stdenv.hostPlatform.system;
in
{
  options.programs.olo-armada = {
    enable = lib.mkEnableOption "Olo Agent Armada standalone Wayland desktop client";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${system}.olo-armada;
      defaultText = lib.literalExpression "olo.packages.\${pkgs.stdenv.hostPlatform.system}.olo-armada";
      description = "The olo-armada package to install.";
    };
  };

  config = lib.mkIf cfg.enable {
    hardware.graphics.enable = lib.mkDefault true;
    environment.systemPackages = [ cfg.package ];
  };
}
