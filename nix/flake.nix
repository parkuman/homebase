{
  description = "Parker's Nix Setup";

  inputs = {
    # shorthand for github.com/NixOS/nixpkgs...
    # nixpkgs.url = "nixpkgs/nixos-25.11";
    nixpkgs.url = "nixpkgs/nixos-unstable";

    disko = {
      url = "github:nix-community/disko/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      # url = "github:nix-community/home-manager/release-25.11";
      url = "github:nix-community/home-manager/master";
      # prevents home-manager from pulling its own version of nixpkgs, avoiding mismatched package sets
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ragenix = {
      url = "github:yaxitech/ragenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # TEMP: nixpkgs PR #597185 (rex-server, rex-terminal) for testing; remove once merged
    nixpkgs-rex.url = "github:NixOS/nixpkgs/d1f80c233a9985b4d7c632d8585c311b2d479d8d";

    # claude-code module (modules/apps/claude-code) takes this flake as a
    # module arg; it must stay declared or `home.nix` fails to evaluate.
    claude-code = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # TEMP: nixpkgs PR #593266 (immich-public-proxy 4.2.0) for testing; remove once merged
    nixpkgs-ipp.url = "github:r-ryantm/nixpkgs/4c8674ef854039e4d6cdc80fbe11db2b1b0f7914";
    # `stable` branch tracks the latest release
    pi = {
      url = "github:earendil-works/pi/stable";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      disko,
      home-manager,
      nix-darwin,
      ragenix,
      pi,
      nixpkgs-rex,
      claude-code,
      nixpkgs-ipp,
      ...
    }:
    let
      user = import ./lib/user.nix;
      # TEMP: Rex from nixpkgs PR #597185; import into any host, then set programs.rex.*
      rexModule = import ./modules/apps/rex { inherit nixpkgs-rex; };
    in
    {
      darwinConfigurations = {
        parker-m3 = nix-darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          specialArgs = { inherit user; };
          modules = [
            rexModule
            ./hosts/macos/parker-m3/configuration.nix
          ];
        };
        cci-m4 = nix-darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          specialArgs = { inherit user; };
          modules = [
            ./hosts/macos/cci-m4/configuration.nix
          ];
        };
      };
      nixosConfigurations = {
        nas = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit user; };
          modules = [
            ./hosts/nixos/nas/configuration.nix
            ./hosts/nixos/nas/disko.nix
            disko.nixosModules.disko
            ragenix.nixosModules.default
          ];
        };
        parker-desktop = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit user; };
          modules = [
            ./hosts/nixos/parker-desktop/configuration.nix
            # we include home-manager as a module here becase we want home-manager
            # to be managed by the flake itself (i.e. we don't have to bootstrap it
            # separately, everything is applied with a nixos-rebuild switch)
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                backupFileExtension = "backup";
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit user pi claude-code; };
                users.${user.username} = {
                  imports = [ ./hosts/nixos/parker-desktop/home.nix ];
                };
              };
            }
          ];
        };
      };
    };
}
