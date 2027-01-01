{
  # Systeme PalinGoneOS
  description = "PalinGoneOS";

  inputs = {
    # Passage à unstable pour les derniers logiciels
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Gestion de flatpak
    nix-flatpak.url = "github:gmodena/nix-flatpak";

    # L'updater de PalinGoneOS (Chemin relatif local au dépôt /etc/nixos)
    palingoneos-updater.url = "path:./updater";
    # Même version de nixpkgs partout (évite un second téléchargement et des écarts de compilateur)
    palingoneos-updater.inputs.nixpkgs.follows = "nixpkgs";
  };

  # Production du flake
  outputs = inputs@{ self, nixpkgs, nix-flatpak, ... }: {

    # Configuration Machine
    nixosConfigurations.palingoneos = nixpkgs.lib.nixosSystem {

      # Architecture en x86_64 (PAS DE SUPPORT ARM)
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };

      # Configuration Principale
      modules = [
        ./configuration.nix
        # Configuration du module Flatpak
        nix-flatpak.nixosModules.nix-flatpak

        {
          system.configurationRevision = self.rev or self.dirtyRev or "unknown";
        }
      ];
    };

    # Clé USB d'installation de PalinGoneOS (voir installer/iso.nix).
    # Construire avec : nix build .#iso   →   result/iso/PalinGoneOS-installateur.iso
    nixosConfigurations.installer = nixpkgs.lib.nixosSystem {
      modules = [ ./installer/iso.nix ];
    };
    packages.x86_64-linux.iso = self.nixosConfigurations.installer.config.system.build.isoImage;

    # Outil qui télécharge la clé d'installation publiée et l'écrit sur une clé USB
    # (voir outils/cle/). Depuis n'importe quel Linux avec Nix :
    #   nix run github:PalinGone-Master/PalinGoneOS#cle
    # (Windows et macOS : les fichiers à télécharger sur la page « Releases » de GitHub.)
    packages.x86_64-linux.cle =
      let
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        python = pkgs.python3.withPackages (p: [ p.textual p.certifi ]);
      in
      pkgs.writeShellApplication {
        name = "palingoneos-cle";
        runtimeInputs = [ python pkgs.util-linux pkgs.udisks ];
        text = ''
          export PGOS_ASSETS="${./installer/ui}"
          exec python3 ${./outils/cle/palingoneos_cle.py} "$@"
        '';
      };
    apps.x86_64-linux.cle = {
      type = "app";
      program = "${self.packages.x86_64-linux.cle}/bin/palingoneos-cle";
    };
  };
}
