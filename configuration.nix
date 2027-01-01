# Configuration principale de PalinGoneOS.
# Aide : `man configuration.nix`, https://search.nixos.org/options et `nixos-help`.

#========================================================================================================
#                                            PalinGoneOS
#========================================================================================================

{ config, lib, pkgs, inputs, ... }:

{
  imports = [
    /etc/palingoneos-local/hardware-configuration.nix   # propre à chaque machine, HORS du dépôt (jamais touché par les mises à jour)
    ./palingoneos-update.nix       # service de mise à jour (polkit)
    ./ssh.nix                      # accès SSH : réseau local uniquement, par clé uniquement
    ./notification-maj.nix         # notification quand une mise à jour est disponible
    ./branding.nix                 # nom, version, fond d'écran, démarrage, fastfetch
    ./gaming.nix                   # Steam, Proton, Wine, Lutris, Heroic
    ./remote.nix                   # Remmina, RustDesk
    ./system-tuning.nix            # recommandations NixOS (disque, impression, compatibilité)
    ./dev-tools.nix                # outils de développement (sur toutes les machines, pour travailler partout)
    ./apps.nix			   # logiciels grand public (Thunderbird, Discord, WhatsApp, Kdenlive...)
    ./virtualisation.nix           # VM Windows (KVM/QEMU) pour les logiciels sans équivalent Linux
    ./scheduler.nix                # Addon du kernel pour l'input lag en jeu et optimisations autonomie
    ./pgos-commands.nix    # commandes pgos-rebuild / pgos-switch / pgos-version
    ./dtui.nix                     # pgos-dtui : bureau en mode texte (mode dégradé, Ctrl+Alt+F8)
    ./utilisateur.nix              # compte principal : identifiant et nom affiché (réglables par machine)
    ./pave-numerique.nix           # pavé numérique allumé dès l'écran de connexion (coupable par machine)
    ./nvidia.nix                   # pilote NVIDIA propriétaire (éteint par défaut, allumé machine par machine)
    ./local.nix                    # réglages propres à CETTE machine (/etc/palingoneos-local/machine.nix)
  
  ];

  #==============================================================================================================================
  # VERSION — le SEUL endroit à modifier pour publier une nouvelle version (doit correspondre au tag Git v31.01).
  # Format « série.numéro » : le numéro a toujours deux chiffres (31.01, 31.02… 31.99), puis 32.01.
  # Ne pas la changer à la main : bash .github/ci/monter-version.sh configuration.nix "phrase"
  # (ajoute aussi la phrase dans NOUVEAUTES.md, que le Centre de maintenance affiche).
  #==============================================================================================================================
  palingoneos.version = "31.01";   # nouveau Centre de maintenance, nouveaux numéros de version, pavé numérique

  # Activation de Nix Experimental
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # Nettoyage automatique : sans ça, le disque se remplit à chaque mise à jour.
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  nix.optimise.automatic = true;

  # Activation "Maximiser et minimiser" GTK 3+4
  systemd.user.services.palingoneos-dconf-buttons = {
    description = "PalinGoneOS - GTK window buttons";

    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];

    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.dconf}/bin/dconf write /org/gnome/desktop/wm/preferences/button-layout \"':minimize,maximize,close'\"";
    };
  };

  # Paquet Non Libre (Steam, etc.)
  nixpkgs.config.allowUnfree = true;

  #==========================================
  # Démarrage
  #==========================================
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 8;

  #==========================================
  # Matériel
  #==========================================
  hardware.graphics.enable = true;
  # Pilotes/firmwares propriétaires redistribuables (Wi-Fi, Bluetooth… sur vraie machine).
  hardware.enableRedistributableFirmware = true;
  # Swap compressé en RAM (aucun swap n'est défini sur le disque).
  zramSwap.enable = true;

  #==========================================
  # Réseau et sécurité
  #==========================================
  # Nom de la machine sur le réseau. Chaque machine peut avoir le sien (l'installateur
  # l'écrit dans /etc/palingoneos-local/machine.nix) ; sinon « palingoneos ».
  networking.hostName = lib.mkDefault "palingoneos";
  networking.networkmanager.enable = true;

  # Pare-feu actif : aucun port entrant n'est ouvert, sauf SSH depuis le réseau local (ssh.nix).
  # Backend nftables : le successeur moderne d'iptables (règles plus rapides et plus lisibles).
  networking.nftables.enable = true;
  networking.firewall.enable = true;

  # SSH : voir ssh.nix (réseau local uniquement, connexion par clé uniquement).

  # sudo : mot de passe obligatoire, réservé au groupe wheel.
  # (La mise à jour du système passe par palingoneos-update.nix, sans règle NOPASSWD.)
  security.sudo.wheelNeedsPassword = true;
  security.sudo.execWheelOnly = true;
  security.polkit.enable = true;

  #==========================================
  # Langue, heure, clavier
  #==========================================
  time.timeZone = "Europe/Paris";

  i18n.defaultLocale = "fr_FR.UTF-8";
  console.keyMap = "fr";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "fr_FR.UTF-8";
    LC_IDENTIFICATION = "fr_FR.UTF-8";
    LC_MEASUREMENT = "fr_FR.UTF-8";
    LC_MONETARY = "fr_FR.UTF-8";
    LC_NAME = "fr_FR.UTF-8";
    LC_NUMERIC = "fr_FR.UTF-8";
    LC_PAPER = "fr_FR.UTF-8";
    LC_TELEPHONE = "fr_FR.UTF-8";
    LC_TIME = "fr_FR.UTF-8";
  };
  services.xserver.xkb.layout = "fr";

  #==========================================
  # Utilisateur
  #==========================================
  # Le compte principal est décrit dans utilisateur.nix (identifiant et nom affiché
  # réglables par machine).

  # Définition propre du shell par défaut pour tous les futurs utilisateurs de votre OS
  users.defaultUserShell = pkgs.bash;

  # Inscription globale et pérenne des chemins dynamiques et statiques dans /etc/shells
  environment.shells = [
    pkgs.bash
    "/run/current-system/sw/bin/bash"
    "/run/current-system/sw/bin/sh"
  ];

  #==========================================
  # Applications
  #==========================================
  # Navigateur.
  programs.firefox = {
    enable = true;
    languagePacks = [ "fr" ];
    policies = {
      RequestedLocales = [ "fr" ];
    };
    preferences = {
      "browser.nova.enabled" = true;
    };
  };

  environment.systemPackages = with pkgs; [
    # Système de base
    vim
    nano
    wget
    curl
    git
    htop
    fastfetch
    gsettings-desktop-schemas

    # L'updater de PalinGoneOS
    inputs.palingoneos-updater.packages.${pkgs.stdenv.hostPlatform.system}.palin-gone-os-updater

    # Suite Bureautique
    libreoffice

    # Magasin d'applications COSMIC
    cosmic-store
  ];

  # COSMIC Desktop
  services.displayManager.cosmic-greeter.enable = true;
  services.desktopManager.cosmic.enable = true;

  # ==========================
  # FLATPAK / FLATHUB
  # ==========================
  services.flatpak.enable = true;

  # Dépôts Flatpak PalinGoneOS
  services.flatpak.remotes = [
    # Flathub
    {
      name = "flathub";
      location = "https://dl.flathub.org/repo/flathub.flatpakrepo";
    }
    # Applets COSMIC
    {
      name = "cosmic";
      location = "https://apt.pop-os.org/cosmic/cosmic.flatpakrepo";
    }
  ];

  # Version de compatibilité des données : NE JAMAIS la modifier après l'installation.
  system.stateVersion = "26.05";
}
