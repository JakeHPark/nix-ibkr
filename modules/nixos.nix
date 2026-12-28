# NixOS module for Interactive Brokers clients.
#
# Installs FHS launchers for the proprietary TWS and IBKR Desktop apps. The
# apps themselves are installed per-user under the XDG data directory by
# IBKR's install4j installers (see the README).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.ibkr;
  ibkr = pkgs.callPackage ../packages/ibkr.nix {
    inherit (cfg.desktop) gpuWorkarounds;
  };
in
{
  options.programs.ibkr = {
    enable = lib.mkEnableOption "Interactive Brokers client launchers";

    desktop = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Install the system-wide IBKR Desktop launcher with first-run setup.";
      };

      gpuWorkarounds = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Enable EGL/GLX workarounds for NVIDIA and hybrid NVIDIA+AMD
          systems (EGL vendor dir override + xcb EGL integration).
          Harmless on other setups; disable if they interfere with a
          working single-vendor configuration.
        '';
      };
    };

    tws = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Install the system-wide Trader Workstation launcher with first-run setup.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages =
      lib.optional cfg.desktop.enable ibkr.ibkr-desktop ++ lib.optional cfg.tws.enable ibkr.tws;
  };
}
