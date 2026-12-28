{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.ib-gateway;
  ibkr = pkgs.callPackage ../packages/ibkr.nix { };
in
{
  options.programs.ib-gateway = {
    enable = lib.mkEnableOption "the system-wide IB Gateway launcher";

    package = lib.mkPackageOption ibkr "ib-gateway" { };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to allow inbound TCP connections to the live and paper IB Gateway API ports.";
    };

    livePort = lib.mkOption {
      type = lib.types.port;
      default = 4001;
      description = "Firewall TCP port for live sessions. Match the Socket Port configured in IB Gateway.";
    };

    paperPort = lib.mkOption {
      type = lib.types.port;
      default = 4002;
      description = "Firewall TCP port for paper sessions. Match the Socket Port configured in IB Gateway.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];
    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [
      cfg.livePort
      cfg.paperPort
    ];
  };
}
