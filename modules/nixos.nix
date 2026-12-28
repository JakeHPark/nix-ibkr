{
  config,
  lib,
  pkgs,
  ...
}:

let
  desktop = config.programs.ibkr-desktop;
  gateway = config.programs.ib-gateway;
  ibkr = pkgs.callPackage ../packages/ibkr.nix {
    inherit (desktop) gpuWorkarounds softwareRendering;
  };
in
{
  options.programs.ibkr-desktop = {
    enable = lib.mkEnableOption "the system-wide IBKR Desktop launcher";

    package = lib.mkPackageOption ibkr "ibkr-desktop" { };

    softwareRendering = lib.mkEnableOption ''
      Mesa software rendering for IBKR Desktop on systems where the login
      window goes black after the splash screen
    '';

    gpuWorkarounds = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Enable the EGL vendor directory and xcb EGL integration workarounds
        for NVIDIA and hybrid NVIDIA+AMD systems.
      '';
    };
  };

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

  config = lib.mkMerge [
    (lib.mkIf desktop.enable {
      environment.systemPackages = [ desktop.package ];
    })

    (lib.mkIf gateway.enable {
      environment.systemPackages = [ gateway.package ];
      networking.firewall.allowedTCPPorts = lib.mkIf gateway.openFirewall [
        gateway.livePort
        gateway.paperPort
      ];
    })
  ];
}
