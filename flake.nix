{
  description = "Generic NixOS images for machines that relay public VPN traffic";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";

    haraspkgs.url = "github:haras-unicorn/haraspkgs/v2.0.0";
    haraspkgs.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { haraspkgs, ... }@inputs:
    haraspkgs.lib.makeFlake {
      inherit inputs;
      modules = [ ./src/nix ];
    };
}
