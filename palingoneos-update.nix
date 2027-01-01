# PalinGoneOS — service de mise à jour du système.
#
# À importer dans configuration.nix :  imports = [ ./hardware-configuration.nix ./palingoneos-update.nix ];
# et à SUPPRIMER de configuration.nix :
#   - la règle sudo NOPASSWD sur nixos-rebuild
#   - le script « palingoneos-update-helper »
#
# Principe : l'interface (utilisateur normal) démarre `palingoneos-update@X.Y.Z.service`.
# Polkit n'autorise que ça, uniquement pour ce nom d'unité, uniquement pour le groupe wheel,
# uniquement depuis une session locale active. Le flake (/etc/nixos#palingoneos) est fixé
# ici : l'utilisateur ne peut plus faire exécuter un flake arbitraire en root.
{ config, lib, pkgs, ... }:

let
  # Traduit la sortie détaillée de Nix (--log-format internal-json) en quelques lignes
  # simples pour le Centre de maintenance, qui en fait sa barre de progression :
  #   @progres A B C D   logiciels téléchargés A sur B, éléments préparés C sur D
  #   @element TEXTE     ce qui est en cours (« copying path '/nix/store/…-firefox-147' … »)
  # Les messages d'erreur et les lignes ordinaires passent tels quels. Le journal reste
  # ainsi léger (pas des milliers de lignes de progression octet par octet).
  filtreProgression = pkgs.writeText "palingoneos-progression.jq" ''
    foreach inputs as $l ({types: {}, c: [0, 0], b: [0, 0], out: null};
      .out = null
      | if ($l | startswith("@nix ")) then
          ($l[5:] | try fromjson catch null) as $j
          | if $j == null then .
            elif $j.action == "start" then
              .types[($j.id | tostring)] = $j.type
              | if ($j.type == 100 or $j.type == 105) and (($j.text // "") != "")
                then .out = "@element " + $j.text else . end
            elif $j.action == "result" and $j.type == 105 then
              .types[($j.id | tostring)] as $t
              | if $t == 103 then .c = [$j.fields[0], $j.fields[1]]
                  | .out = "@progres \(.c[0]) \(.c[1]) \(.b[0]) \(.b[1])"
                elif $t == 104 then .b = [$j.fields[0], $j.fields[1]]
                  | .out = "@progres \(.c[0]) \(.c[1]) \(.b[0]) \(.b[1])"
                else . end
            elif $j.action == "msg" and ($j.level // 9) <= 1 then .out = ($j.msg // "")
            else . end
        else .out = $l end;
      select(.out != null and .out != "") | .out)
  '';

  updateScript = pkgs.writeShellApplication {
    name = "palingoneos-update-run";
    runtimeInputs = [ pkgs.git pkgs.util-linux pkgs.coreutils pkgs.jq config.nix.package config.systemd.package ];
    text = ''
      VERSION="''${1:-}"

      # Seul un numéro de version est accepté (pas de chemin, pas d'option git) :
      # 31.01 (format actuel) ou 0.31.54 (ancien format, gardé pour la passerelle).
      if ! [[ "$VERSION" =~ ^([0-9]+\.[0-9]{2}|[0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
        echo "Version invalide : « $VERSION »" >&2
        exit 2
      fi

      # Une seule mise à jour à la fois.
      exec 9>/run/palingoneos-update.lock
      if ! flock -n 9; then
        echo "Une mise à jour est déjà en cours." >&2
        exit 3
      fi

      cd /etc/nixos
      PREV="$(git rev-parse HEAD)"

      echo "==> Téléchargement de la version $VERSION"
      git fetch --tags --force origin

      # Optionnel mais recommandé une fois tes tags signés (git tag -s) :
      # git verify-tag "v$VERSION"

      git checkout --force "v$VERSION"

      # Le fichier matériel (disques, pilotes) est propre à chaque machine.
      # Il est soit encore dans le dépôt (anciennes versions), soit rangé dans
      # /etc/palingoneos-local/ (versions récentes). S'il n'est nulle part,
      # la construction échouerait : on s'arrête avant, avec un message clair.
      if [ ! -f /etc/nixos/hardware-configuration.nix ] && \
         [ ! -f /etc/palingoneos-local/hardware-configuration.nix ]; then
        echo "==> ÉCHEC : fichier /etc/palingoneos-local/hardware-configuration.nix introuvable" >&2
        echo "==> Retour à la version précédente" >&2
        git checkout --force "$PREV"
        exit 1
      fi

      echo "==> Construction et activation du système (patience…)"
      # Le système en service AVANT la mise à jour (pour savoir ensuite s'il a changé).
      AVANT="$(readlink -f /run/current-system)"
      # --impure : autorise Nix à lire /etc/palingoneos-local/, qui est en dehors du dépôt.
      # --log-format internal-json + filtre : donne au Centre de maintenance sa vraie barre de
      # progression (voir filtreProgression plus haut). pipefail garde le code de nixos-rebuild.
      if ! /run/current-system/sw/bin/nixos-rebuild switch --impure --flake /etc/nixos#palingoneos \
          --log-format internal-json 2>&1 | jq -nrR --unbuffered -f ${filtreProgression}; then
        # Échec APRÈS l'installation : le nouveau système est déjà en place (et au
        # démarrage), seuls un ou plusieurs services n'ont pas voulu (re)démarrer à chaud.
        # Ce n'est pas un échec de la mise à jour : on garde la nouvelle version
        # (revenir en arrière dans /etc/nixos mettrait le dépôt en désaccord avec le système).
        if [ "$(readlink -f /run/current-system)" != "$AVANT" ]; then
          echo "==> Le nouveau système est installé, mais ces services n'ont pas redémarré :"
          systemctl --failed --no-legend --plain || true
          echo "==> Ils repartiront au prochain redémarrage de l'ordinateur."
          echo "==> Mise à jour terminée (redémarrage conseillé)"
          exit 0
        fi
        echo "==> ÉCHEC : retour à la version précédente" >&2
        git checkout --force "$PREV"
        exit 1
      fi

      echo "==> Mise à jour terminée"
    '';
  };
in
{
  systemd.services."palingoneos-update@" = {
    description = "PalinGoneOS — mise à jour vers la version %i";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${updateScript}/bin/palingoneos-update-run %i";
      Environment = "HOME=/root";
    };
    # Sans ces deux lignes, `nixos-rebuild switch` peut redémarrer ce service pendant qu'il tourne.
    restartIfChanged = false;
    stopIfChanged = false;
  };

  security.polkit.enable = true;
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("verb") == "start" &&
          /^palingoneos-update@([0-9]+\.[0-9]{2}|[0-9]+\.[0-9]+\.[0-9]+)\.service$/.test(action.lookup("unit")) &&
          subject.local && subject.active &&
          subject.isInGroup("wheel")) {
        return polkit.Result.YES;
      }
    });
  '';
}
