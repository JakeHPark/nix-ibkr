{
  description = "Nix packages for Interactive Brokers Desktop, TWS, IB Gateway, and Client Portal Gateway";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      overlay =
        final: _:
        let
          ibkr = final.callPackage ./packages/ibkr.nix { };
        in
        {
          inherit (ibkr)
            ibkr-desktop
            ibkr-tws
            ib-gateway
            ib-gateway-latest
            ;
          ibkr-client-portal-gateway = final.callPackage ./packages/client-portal-gateway.nix { };
        };
    in
    {
      overlays.default = overlay;

      packages.x86_64-linux =
        let
          pkgs = import nixpkgs {
            system = "x86_64-linux";
            overlays = [ overlay ];
            config.allowUnfreePredicate =
              pkg:
              builtins.elem (nixpkgs.lib.getName pkg) [
                "ib-gateway"
                "ib-gateway-latest"
                "ibkr-client-portal-gateway"
              ];
          };
        in
        {
          inherit (pkgs)
            ibkr-desktop
            ibkr-tws
            ib-gateway
            ib-gateway-latest
            ibkr-client-portal-gateway
            ;
          default = pkgs.ibkr-desktop;
        };

      nixosModules.default = import ./modules/nixos.nix;
    };
}
