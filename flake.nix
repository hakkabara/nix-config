{
  description = "Hakkabara NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Opt-in package source for individual fast-moving applications.
    #
    # The system remains on NixOS 26.05 stable. Packages from this
    # input must be selected explicitly through pkgsUnstable.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Floorp was removed from nixpkgs in December 2026. Until a
    # replacement is decided, Floorp alone comes from the last
    # nixos-unstable revision that still had it (lock of 2026-11-21).
    nixpkgs-floorp.url = "github:NixOS/nixpkgs/2786a2a72088ecf32aea5b3ec52099e6a7cff78f";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    wl-x11-clipsync = {
      url = "github:Kyubai/wl-x11-clipsync";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-flatpak = {
      url = "github:gmodena/nix-flatpak";
    };

    # DankMaterialShell desktop shell.
    #
    # Use the official upstream DMS flake directly. DMS upstream itself
    # targets nixos-unstable, so reuse our already pinned unstable package
    # set instead of introducing a second independent Nixpkgs revision.
    dms = {
      url = "github:AvengeMedia/DankMaterialShell/v2.1.2";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Zellij scratchpads and companion CLI.
    #
    # The concrete upstream revision is pinned in flake.lock.
    zellij-tools = {
      url = "github:b0o/zellij-tools";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Fluxer chat client (SurfVM only).
    #
    # The concrete upstream revision is pinned in flake.lock.
    fluxer = {
      url = "github:Hy4ri/fluxer-flake";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };

  outputs =
    {
      nixpkgs,
      nixpkgs-unstable,
      nixpkgs-floorp,
      home-manager,
      sops-nix,
      disko,
      plasma-manager,
      wl-x11-clipsync,
      nix-flatpak,
      dms,
      zellij-tools,
      fluxer,
      ...
    }:
    let
      system = "x86_64-linux";

      # A second package set used only by modules that explicitly opt in.
      # `pkgs` remains the NixOS 26.05 stable package set.
      pkgsUnstable = nixpkgs-unstable.legacyPackages.${system};
      # Frozen package set for Floorp only, see the inputs.
      pkgsFloorp = nixpkgs-floorp.legacyPackages.${system};
      # Dedicated unstable package set for explicitly selected
      # proprietary applications such as TeamViewer.
      pkgsUnstableUnfree = import nixpkgs-unstable {
        inherit system;
        config.allowUnfree = true;
      };

      # Custom DFIR packages use the same pinned unstable revision they were
      # developed against. Unfree is allowed only in this dedicated package set.
      pkgsDfirBase = import nixpkgs-unstable {
        inherit system;
        config.allowUnfree = true;
      };
      pkgsDfir = import ./packages { pkgsUnstable = pkgsDfirBase; };
    in
    {
      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt-tree;

      # Expose custom packages for local per-package and batch builds.
      packages.${system} = pkgsDfir;

      # NixOS VM tests for infrastructure modules. Kept out of `checks` so CI
      # and `nix flake check` stay fast; run them where a change touches the
      # tested modules, e.g. `nix build .#vmTests.deployment -L`.
      legacyPackages.${system}.vmTests = {
        deployment = nixpkgs.legacyPackages.${system}.testers.runNixOSTest ./tests/deployment;
      };

      nixosConfigurations = {
        deploy-vm = nixpkgs.lib.nixosSystem {
          inherit system;

          specialArgs = {
            inherit pkgsDfir pkgsUnstableUnfree;
          };

          modules = [
            ./hosts/deploy-vm

            disko.nixosModules.disko
            home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops

            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;

                backupFileExtension = "hm-backup";
                overwriteBackup = true;

                # The shared Home Manager module tree imports these modules
                # declaratively even on hosts where only a subset is enabled.
                extraSpecialArgs = {
                  inherit
                    pkgsUnstable
                    zellij-tools
                    fluxer
                    ;
                };
              };
            }
          ];
        };

        work-vm = nixpkgs.lib.nixosSystem {
          inherit system;

          specialArgs = {
            inherit
              pkgsDfir
              pkgsUnstable
              pkgsUnstableUnfree
              dms
              wl-x11-clipsync
              ;
          };

          modules = [
            ./hosts/work-vm

            nix-flatpak.nixosModules.nix-flatpak
            disko.nixosModules.disko
            home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops

            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;

                # Preserve a colliding existing user file instead of failing
                # Home Manager activation. A later activation may replace
                # the previous automatic backup.
                backupFileExtension = "hm-backup";
                overwriteBackup = true;

                # Home Manager itself remains on release-26.05/stable.
                #
                # pkgsUnstable is exposed only for modules that explicitly
                # opt into fast-moving applications such as Niri/Zellij.
                extraSpecialArgs = {
                  inherit
                    pkgsUnstable
                    pkgsFloorp
                    zellij-tools
                    fluxer
                    ;
                };
              };
            }
          ];
        };

        surf-vm = nixpkgs.lib.nixosSystem {
          inherit system;

          specialArgs = {
            inherit
              pkgsUnstableUnfree
              wl-x11-clipsync
              ;
          };

          modules = [
            ./hosts/surf-vm

            nix-flatpak.nixosModules.nix-flatpak
            home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            disko.nixosModules.disko

            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;

                # Preserve a colliding existing user file instead of failing
                # Home Manager activation. A later activation may replace
                # the previous automatic backup.
                backupFileExtension = "hm-backup";
                overwriteBackup = true;

                # Extra arguments available to Home Manager modules.
                #
                # Modules use stable `pkgs` unless they explicitly request
                # and select something from `pkgsUnstable`.
                extraSpecialArgs = {
                  inherit
                    plasma-manager
                    pkgsUnstable
                    pkgsFloorp
                    zellij-tools
                    fluxer
                    ;
                };
              };
            }
          ];
        };

      };
    };
}
