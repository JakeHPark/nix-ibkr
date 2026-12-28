{
  description = "Nix wrappers for Interactive Brokers TWS and IBKR Desktop";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { nixpkgs, ... }:
    {
      packages.x86_64-linux =
        let
          ibkr = nixpkgs.legacyPackages.x86_64-linux.callPackage ./packages/ibkr.nix { };
        in
        {
          inherit (ibkr) ibkr-desktop tws;
          default = ibkr.ibkr-desktop;
        };

      nixosModules.default = import ./modules/nixos.nix;
    };
}
