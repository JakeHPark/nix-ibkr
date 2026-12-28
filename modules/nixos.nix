{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.ibkr-desktop;
  ibkr = pkgs.callPackage ../packages/ibkr.nix {
    inherit (cfg) gpuWorkarounds;
  };
in
{
  options.programs.ibkr-desktop = {
    enable = lib.mkEnableOption "the system-wide IBKR Desktop launcher";

    package = lib.mkPackageOption ibkr "ibkr-desktop" { };

    gpuWorkarounds = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Enable the EGL vendor directory and xcb EGL integration workarounds
        for NVIDIA and hybrid NVIDIA+AMD systems.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];
  };
}
