# PalinGoneOS — pgos-dtui : un bureau en mode texte (onglets, cadres, souris), aux couleurs
# de PalinGoneOS. Sert de « mode dégradé » quand l'affichage graphique ne fonctionne plus
# (carte graphique en panne), ou simplement à qui aime le terminal.
#
#   - Ctrl+Alt+F8 : écran de connexion texte moderne (kmscon : souris, accents, polices,
#     couleurs PalinGoneOS). Une fois connecté, le bureau texte s'ouvre tout seul.
#     Ctrl+Alt+F1 ramène à COSMIC.
#   - Dans n'importe quel terminal (Terminal COSMIC, Ctrl+Alt+F3, SSH) : taper pgos-dtui.
#
# Les écrans texte habituels (Ctrl+Alt+F2 à F6) ne changent pas : ils restent le dernier
# recours si même l'écran F8 ne démarre pas.
# Pour retirer l'écran F8 d'une machine (dans /etc/palingoneos-local/machine.nix) :
#   palingoneos.dtui.console = false;
#
# Le nom : D.T. comme Dylan Thomas, et TUI (« interface en mode texte »).
{ config, lib, pkgs, ... }:

let
  cfg = config.palingoneos.dtui;

  # Thèmes, réglages et disposition du bureau (dossier dtui/ du dépôt).
  dossier = ./dtui;

  # Les applications du bureau.
  applis = with pkgs; [
    zellij        # le « bureau » : onglets, cadres, fenêtres flottantes, souris
    mc            # Midnight Commander : fichiers
    libqalculate  # qalc : calculette (pourcentages, unités)
    micro         # bloc-notes (Ctrl+S, Ctrl+C, Ctrl+V, souris)
    calcurse      # agenda et tâches
    btop          # état de l'ordinateur (processeur, mémoire, disques, réseau)
    bluetuith     # Bluetooth
  ];

  pgosDtui = pkgs.writeShellApplication {
    name = "pgos-dtui";
    runtimeInputs = applis ++ [ pkgs.coreutils ];
    text = lib.replaceStrings [ "@DTUI@" ] [ "${dossier}" ] (builtins.readFile ./dtui/pgos-dtui.sh);
  };

  pgosDtuiMan = pkgs.runCommand "pgos-dtui-man" { } ''
    install -Dm644 ${./dtui/pgos-dtui.1} $out/share/man/man1/pgos-dtui.1
  '';

  # kmscon : le terminal plein écran de Ctrl+Alt+F8, aux couleurs de PalinGoneOS.
  # (Les couleurs : noir #0B0A0E, violet #7A007A / #B24AB2, lilas #E3A9E3, blanc #F7F3F8.)
  kmsconConf = pkgs.writeTextDir "kmscon.conf" ''
    term=xterm-256color
    xkb-layout=${config.services.xserver.xkb.layout}
    font-name=JetBrainsMono Nerd Font Mono
    mouse
    palette=custom
    palette-black=11,10,14
    palette-red=214,72,96
    palette-green=112,196,140
    palette-yellow=226,186,96
    palette-blue=156,92,214
    palette-magenta=178,74,178
    palette-cyan=120,186,206
    palette-light-grey=207,198,211
    palette-dark-grey=96,86,104
    palette-light-red=240,110,130
    palette-light-green=150,224,170
    palette-light-yellow=240,210,130
    palette-light-blue=196,150,240
    palette-light-magenta=227,169,227
    palette-light-cyan=160,214,230
    palette-white=247,243,248
    palette-foreground=236,230,240
    palette-background=11,10,14
  '';

  # Connexion sur l'écran F8 : l'écran de connexion habituel (identifiant, mot de passe),
  # avec une marque qui dit au terminal d'ouvrir ensuite le bureau texte.
  connexion = pkgs.writeShellScript "pgos-dtui-connexion" ''
    export PGOS_DTUI_CONSOLE=1
    exec ${config.services.getty.loginProgram} -p
  '';
in
{
  options.palingoneos.dtui.console = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Écran texte de secours sur Ctrl+Alt+F8 (kmscon), qui ouvre pgos-dtui après la connexion.";
  };

  config = {
    environment.systemPackages = applis ++ [ pgosDtui pgosDtuiMan ];

    # Police du terminal F8, avec les symboles utilisés par les barres et les icônes.
    fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];

    systemd.services.pgos-dtui-console = lib.mkIf cfg.console {
      description = "PalinGoneOS — bureau en mode texte sur Ctrl+Alt+F8";
      documentation = [ "man:pgos-dtui(1)" ];
      after = [
        "systemd-user-sessions.service"
        "plymouth-quit-wait.service"
        "systemd-vconsole-setup.service"
      ];
      conflicts = [ "getty@tty8.service" ];
      wantedBy = [ "multi-user.target" ];
      # Une mise à jour ne ferme pas une session ouverte sur F8.
      restartIfChanged = false;
      # Après une déconnexion, l'écran de connexion revient (Restart). Si kmscon n'arrive
      # pas à démarrer (affichage en panne), il abandonne après 5 essais au lieu de
      # boucler : les écrans Ctrl+Alt+F2 à F6 restent là.
      startLimitIntervalSec = 60;
      startLimitBurst = 5;
      unitConfig = {
        IgnoreOnIsolate = true;
        ConditionPathExists = "/dev/tty0";
      };
      serviceConfig = {
        ExecStart = "${pkgs.kmscon}/bin/kmscon --configdir ${kmsconConf} --vt=tty8 --no-switchvt --login -- ${connexion}";
        Environment = [ "XKB_CONFIG_ROOT=${config.services.xserver.xkb.dir}" ];
        Restart = "always";
        RestartSec = "2s";
        UtmpIdentifier = "tty8";
        TTYPath = "/dev/tty8";
        TTYReset = true;
        TTYVHangup = true;
        TTYVTDisallocate = true;
      };
    };

    # Après la connexion sur F8, le bureau texte s'ouvre tout seul.
    # En le quittant, on retrouve un terminal normal (taper « exit » pour se déconnecter).
    programs.bash.interactiveShellInit = lib.mkIf cfg.console (lib.mkAfter ''
      if [ -n "''${PGOS_DTUI_CONSOLE:-}" ] && [ -z "''${ZELLIJ:-}" ]; then
        unset PGOS_DTUI_CONSOLE
        pgos-dtui
      fi
    '');
  };
}
