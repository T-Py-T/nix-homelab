{
  description = "A modular, extensible NixOS homelab built with flake-parts";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      flake-parts,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } (
      { lib, ... }:
      {
        systems = [
          "x86_64-linux"
          "aarch64-linux"
        ];

        imports = [
          ./machines/nixos
          ./modules/devshell.nix
        ];

        perSystem =
          { pkgs, system, ... }:
          {
            checks = {
              service-wiring = import ./tests/service-wiring.nix {
                inherit pkgs lib;
                host = self.nixosConfigurations.alison;
              };
              secret-store-paths = import ./tests/secret-store-paths.nix {
                inherit pkgs;
                inherit (inputs.nixpkgs.lib) nixosSystem;
              };
              caddy-upstreams = import ./tests/caddy-upstreams.nix {
                inherit pkgs;
                inherit (inputs.nixpkgs.lib) nixosSystem;
              };
              profiles = import ./tests/profiles.nix {
                inherit pkgs;
                inherit (inputs.nixpkgs.lib) nixosSystem;
              };
            }
            // lib.optionalAttrs (system == "aarch64-linux") {
              miniflux-grafana-vm = import ./tests/miniflux-grafana.nix {
                inherit pkgs;
                sourceRevision = self.rev or "dirty";
              };
            };
          };
      }
    );
}
