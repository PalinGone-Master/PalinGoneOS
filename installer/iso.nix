# PalinGoneOS — clé USB d'installation.
#
# Construire l'image (depuis le dossier du dépôt) :   nix build .#iso
# Résultat :                                          result/iso/PalinGoneOS-installateur.iso
#
# Base : l'ISO « minimale » officielle de NixOS (mode texte), en français,
# qui lance automatiquement l'installateur palingoneos-install au démarrage.
# L'ISO ne contient PAS PalinGoneOS : l'installateur télécharge toujours la
# dernière version publiée sur GitHub. Inutile donc de la refaire à chaque version.
{ config, lib, pkgs, modulesPath, ... }:

let
  # Le moteur : tout le travail sur le disque (installer/palingoneos-install.sh).
  # Lancé seul, c'est aussi l'installateur en mode texte simple (secours).
  moteur = pkgs.writeShellApplication {
    name = "palingoneos-install-moteur";
    runtimeInputs = [
      pkgs.git
      pkgs.pciutils # lspci : détection de la carte graphique
      pkgs.util-linux # lsblk, sfdisk, wipefs, findmnt
      pkgs.dosfstools # mkfs.fat
      pkgs.e2fsprogs # mkfs.ext4
      pkgs.lvm2 # dmsetup : libérer les volumes LVM et chiffrés d'un ancien système
      pkgs.gawk
      pkgs.gnused
      pkgs.coreutils
      pkgs.networkmanager # nmtui (Wi-Fi)
      config.systemd.package # udevadm, systemctl
      config.system.build.nixos-install
      config.system.build.nixos-generate-config
      pkgs.nixos-enter
    ];
    text = builtins.readFile ./palingoneos-install.sh;
  };

  # L'interface chaleureuse (installer/ui/installateur.py) : logo, heure, étapes,
  # barre de progression. Elle pose les questions et appelle le moteur étape par étape.
  python = pkgs.python3.withPackages (ps: [ ps.textual ]);
  installateur = pkgs.writeShellApplication {
    name = "palingoneos-install";
    runtimeInputs = [ python pkgs.util-linux pkgs.coreutils ];
    text = ''
      export PGOS_MOTEUR="${moteur}/bin/palingoneos-install-moteur"
      export PGOS_ASSETS="${./ui}"
      # Une seule installation à la fois, même si un autre écran en lance une.
      exec 9>/run/palingoneos-install.verrou
      if ! flock -n 9; then
        echo "L'installation est déjà ouverte sur un autre écran (Ctrl+Alt+F7 ou Ctrl+Alt+F1)."
        exit 1
      fi
      if [ "''${1:-}" = "--texte" ]; then exec "$PGOS_MOTEUR"; fi
      code=0
      # Lancé DEPUIS le dossier ui (et non en copiant le fichier seul), pour qu'il trouve
      # la charte commune palingone_tui.py posée à côté.
      python3 "${./ui}/installateur.py" || code=$?
      case "$code" in
        0 | 10) exit "$code" ;; # 0 = terminé, 10 = annulé par la personne
        3) echo "Écran trop petit pour l'interface : passage au mode texte simple." ;;
        *) echo "L'interface a rencontré un problème : passage au mode texte simple." ;;
      esac
      sleep 3
      exec "$PGOS_MOTEUR"
    '';
  };

  # L'écran de l'installateur (Ctrl+Alt+F7) : kmscon, pour les vraies couleurs, une police
  # lisible et la souris. Connexion automatique du compte « nixos » de la clé.
  kmsconConf = pkgs.writeTextDir "kmscon.conf" ''
    term=xterm-256color
    xkb-layout=fr
    font-name=DejaVu Sans Mono
    font-size=14
    mouse
  '';
  connexion = pkgs.writeShellScript "palingoneos-install-connexion" ''
    export PGOS_INSTALL_CONSOLE=1
    exec ${config.services.getty.loginProgram} -p -f nixos
  '';

  # Thème du menu de démarrage (GRUB) aux couleurs de PalinGoneOS.
  # Les images et theme.txt sont dans installer/grub-theme/ ; les polices sont
  # fabriquées ici, à partir de DejaVu Sans (GRUB a besoin de son propre format .pf2).
  themeGrub = pkgs.runCommand "palingoneos-grub-theme" { nativeBuildInputs = [ pkgs.grub2 ]; } ''
    mkdir -p $out
    cp ${./grub-theme}/* $out/
    polices=${pkgs.dejavu_fonts}/share/fonts/truetype
    grub-mkfont -s 24 -o $out/dejavu-sans-24.pf2 $polices/DejaVuSans.ttf
    grub-mkfont -s 20 -o $out/dejavu-sans-20.pf2 $polices/DejaVuSans.ttf
    grub-mkfont -s 24 -o $out/dejavu-sans-bold-24.pf2 $polices/DejaVuSans-Bold.ttf
  '';
in
{
  imports = [ "${modulesPath}/installer/cd-dvd/installation-cd-minimal.nix" ];

  nixpkgs.hostPlatform = "x86_64-linux";

  # Nom du fichier et de la clé.
  image.baseName = lib.mkForce "PalinGoneOS-installateur";
  isoImage.volumeID = "PALINGONEOS_INSTALL";
  # Menu de démarrage : thème PalinGoneOS, entrée principale « Installer PalinGoneOS ».
  isoImage.grubTheme = themeGrub;
  isoImage.prependToMenuLabel = "Installer ";
  isoImage.appendToMenuLabel = lib.mkForce "";
  system.nixos.distroName = "PalinGoneOS";
  system.nixos.label = "";
  # Compression plus rapide à construire (l'image est un peu plus grosse).
  isoImage.squashfsCompression = "zstd -Xcompression-level 6";

  # Français : clavier AZERTY dès le démarrage, messages en français.
  console.keyMap = "fr";
  i18n.defaultLocale = "fr_FR.UTF-8";
  time.timeZone = "Europe/Paris";

  # Pas d'accès à distance sur la clé (inutile, et les comptes n'ont pas de mot de passe).
  services.openssh.enable = lib.mkForce false;

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  environment.systemPackages = [ installateur moteur pkgs.git pkgs.pciutils ];

  # L'écran moderne de l'installateur, sur Ctrl+Alt+F7 (hors des écrans 1 à 6 que le
  # système gère lui-même). S'il ne démarre pas (carte graphique capricieuse),
  # on revient à l'écran texte habituel (Ctrl+Alt+F1), qui lance alors l'installateur.
  fonts.fontconfig.enable = lib.mkForce true;
  fonts.packages = [ pkgs.dejavu_fonts ];
  systemd.targets.getty.wants = lib.mkForce [ ];
  systemd.services.palingoneos-install-ecran = {
    description = "PalinGoneOS — écran de l'installateur (kmscon, Ctrl+Alt+F7)";
    after = [ "systemd-user-sessions.service" "systemd-vconsole-setup.service" "network.target" ];
    wantedBy = [ "multi-user.target" ];
    onFailure = [ "palingoneos-install-secours.service" ];
    startLimitIntervalSec = 60;
    startLimitBurst = 3;
    unitConfig.ConditionPathExists = "/dev/tty0";
    serviceConfig = {
      ExecStart = "${pkgs.kmscon}/bin/kmscon --configdir ${kmsconConf} --vt=tty7 --login -- ${connexion}";
      Environment = [ "XKB_CONFIG_ROOT=${config.services.xserver.xkb.dir}" ];
      Restart = "always";
      RestartSec = "2s";
      UtmpIdentifier = "tty7";
      TTYPath = "/dev/tty7";
      TTYReset = true;
      TTYVHangup = true;
      TTYVTDisallocate = true;
    };
  };
  systemd.services.palingoneos-install-secours = {
    description = "PalinGoneOS — installateur sur l'écran texte habituel (secours)";
    wants = [ "autovt@tty1.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.kbd}/bin/chvt 1";
    };
  };

  # Message affiché au-dessus de l'invite de connexion.
  services.getty.helpLine = lib.mkForce ''
    Installation de PalinGoneOS : elle démarre toute seule sur Ctrl+Alt+F7.
    Pour la relancer : sudo palingoneos-install   (mode texte simple : sudo palingoneos-install --texte)
    Pour se connecter au Wi-Fi : nmtui
  '';

  # Lance l'installateur automatiquement, une seule fois : sur l'écran moderne (F7),
  # ou sur le premier écran texte si l'écran moderne n'a pas pu démarrer.
  programs.bash.loginShellInit = ''
    if [ -z "''${PGOS_INSTALL_LANCE:-}" ] && { [ -n "''${PGOS_INSTALL_CONSOLE:-}" ] || [ "$(tty)" = /dev/tty1 ]; }; then
      export PGOS_INSTALL_LANCE=1
      sudo palingoneos-install || echo "Pour recommencer l'installation, tapez : sudo palingoneos-install"
    fi
  '';
}
