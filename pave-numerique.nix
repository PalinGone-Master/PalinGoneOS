# PalinGoneOS — pavé numérique allumé au démarrage (écran de connexion et session).
#
# COSMIC sait le faire, mais ne le propose pas encore dans ses Paramètres : c'est le
# réglage « numlock_state » du compositeur (cosmic-comp, clé keyboard_config).
#   BootOn   : allumé à chaque démarrage   (réglage PalinGoneOS)
#   BootOff  : éteint à chaque démarrage   (réglage d'origine de COSMIC)
#   LastBoot : comme au dernier arrêt
#
# Il est posé à deux endroits :
#   - en réglage par défaut du système (share/cosmic/…) : vaut pour tous les comptes,
#     tant que personne ne l'a changé pour lui-même ;
#   - dans le dossier de l'écran de connexion (compte cosmic-greeter), pour que le mot de
#     passe se tape au pavé numérique dès l'allumage.
#
# Sur un portable dont le pavé est caché dans les lettres (U I O, J K L…), ces lettres
# taperaient des chiffres : dans /etc/palingoneos-local/machine.nix de cette machine,
#   palingoneos.paveNumerique = false;
{ config, lib, pkgs, ... }:

let
  reglage = ''
    (
        numlock_state: BootOn,
    )
  '';

  # Réglage par défaut du système, à l'endroit où COSMIC cherche les siens
  # (/run/current-system/sw/share/cosmic/com.system76.CosmicComp/v1/keyboard_config).
  defautSysteme = pkgs.writeTextDir "share/cosmic/com.system76.CosmicComp/v1/keyboard_config" reglage;

  dossierConnexion = "/var/lib/cosmic-greeter/.config/cosmic/com.system76.CosmicComp/v1";
in
{
  options.palingoneos.paveNumerique = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Allume le pavé numérique au démarrage (écran de connexion et session COSMIC).
      À mettre à false, dans machine.nix, sur un portable dont le pavé numérique est
      caché dans les touches des lettres.
    '';
  };

  config = lib.mkMerge [
    (lib.mkIf (config.palingoneos.paveNumerique && config.services.desktopManager.cosmic.enable) {
      environment.systemPackages = [ defautSysteme ];

      systemd.tmpfiles.settings."10-palingoneos-pave-numerique" = lib.mkIf config.services.displayManager.cosmic-greeter.enable {
        "/var/lib/cosmic-greeter/.config".d = { user = "cosmic-greeter"; group = "cosmic-greeter"; mode = "0755"; };
        "/var/lib/cosmic-greeter/.config/cosmic".d = { user = "cosmic-greeter"; group = "cosmic-greeter"; mode = "0755"; };
        "/var/lib/cosmic-greeter/.config/cosmic/com.system76.CosmicComp".d = { user = "cosmic-greeter"; group = "cosmic-greeter"; mode = "0755"; };
        "${dossierConnexion}".d = { user = "cosmic-greeter"; group = "cosmic-greeter"; mode = "0755"; };
        # « L+ » : lien vers le réglage du système, remis en place à chaque démarrage.
        "${dossierConnexion}/keyboard_config"."L+".argument =
          "${defautSysteme}/share/cosmic/com.system76.CosmicComp/v1/keyboard_config";
      };
    })

    # Pavé coupé sur cette machine : on retire le réglage de l'écran de connexion.
    (lib.mkIf (!config.palingoneos.paveNumerique) {
      systemd.tmpfiles.settings."10-palingoneos-pave-numerique" = {
        "${dossierConnexion}/keyboard_config".r = { };
      };
    })
  ];
}
