# shellcheck shell=bash
# PalinGoneOS — moteur de l'installateur (en français).
#
# Deux façons de s'en servir :
#   - palingoneos-install-moteur            l'installateur en mode texte simple (secours) ;
#   - palingoneos-install-moteur <étape>    une étape à la fois, appelée par l'interface
#     (installer/ui/installateur.py) : verifier, internet, disques, contenu, valider,
#     proposer-identifiant, preparer, materiel, compte, telecharger, installer,
#     motdepasse, terminer.
# La logique des disques est la même dans les deux cas (fonctions etape_* ci-dessous).
#
# Étapes : Internet → choix du disque → préparation du disque → détection du matériel
#          → compte (nom affiché, identifiant, nom de la machine) → téléchargement de PalinGoneOS
#          → installation → mot de passe.

DEPOT="https://github.com/PalinGone-Master/PalinGoneOS"
CIBLE="/mnt"
LOCAL="$CIBLE/etc/palingoneos-local"
# Mémoire de secours (fichier d'échange) utilisée seulement pendant l'installation.
ECHANGE="$CIBLE/.echange-installation"
# Ce que les étapes se transmettent quand l'interface les appelle une par une.
ETAT="/run/palingoneos-install"

#==========================================
# Affichage
#==========================================
ENTETE="Installation de PalinGoneOS"
BILAN=() # étapes terminées, rappelées en haut de chaque écran

# Nouvel écran : on efface tout, puis en-tête souligné, bilan, et titre de l'étape.
ecran() {
  clear || true
  printf '\033[1;35m%s\n%s\033[0m\n\n' "$ENTETE" "${ENTETE//?/=}"
  if [ "${#BILAN[@]}" -gt 0 ]; then
    printf '  [OK] %s\n' "${BILAN[@]}"
    echo
  fi
  if [ -n "${1:-}" ]; then printf '\033[1m%s\033[0m\n\n' "$1"; fi
}
fait() { BILAN+=("$1"); }
info() { printf '%s\n' "$*"; }
attention() { printf '\033[1;33m%s\033[0m\n' "$*"; }
stop() {
  printf '\n\033[1;31mProblème : %s\033[0m\n' "$*" >&2
  exit 1
}
sur_erreur() { stop "l'installation s'est arrêtée à cause d'une erreur (ligne $1)."; }
annuler() {
  printf '\n\033[1;33m%s\033[0m\n' "Installation annulée : rien n'a été modifié."
  exit 1
}
pause() { read -rp "${1:-Appuyez sur Entrée pour continuer...}" _; }

# Nom affiché : lettres (accents compris), chiffres, espaces, apostrophes, points, tirets.
# (Locale UTF-8 forcée ici pour que « é » compte comme une lettre quoi qu'il arrive.)
nom_valide() {
  local LC_ALL=C.UTF-8
  [[ "$1" =~ ^[[:alnum:]\ \'._-]{1,40}$ ]]
}

# Propose un identifiant à partir du nom affiché : « Marie-José » → « marie-jose ».
# (Minuscules, accents retirés, autres caractères remplacés par des tirets.)
identifiant_depuis() {
  local -x LC_ALL=C.UTF-8 # -x : transmis aussi à sed et tr
  local s
  s="$(printf '%s' "$1" | sed -e 's/[àâäáãåÀÂÄÁÃÅ]/a/g; s/[çÇ]/c/g; s/[éèêëÉÈÊË]/e/g' \
    -e 's/[îïíìÎÏÍÌ]/i/g; s/[ôöóòõÔÖÓÒÕ]/o/g; s/[ùûüúÙÛÜÚ]/u/g; s/[ÿýŸÝ]/y/g' \
    -e 's/[ñÑ]/n/g; s/[œŒ]/oe/g; s/[æÆ]/ae/g')"
  s="$(printf '%s' "$s" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9-' '-' |
    sed -e 's/--*/-/g; s/^[-0-9]*//; s/-*$//' | cut -c1-30)"
  printf '%s' "${s:-utilisateur}"
}

# Identifiant : minuscule au début, puis minuscules, chiffres, « - » ou « _ » (31 au plus),
# et pas un nom déjà pris par le système (comptes et groupes de NixOS).
identifiant_valide() {
  [[ "$1" =~ ^[a-z][a-z0-9_-]{0,30}$ ]] || return 1
  case "$1" in
    root | admin | nixos | nobody | nogroup | users | wheel | nixbld* | systemd-* | \
      avahi | cosmic-greeter | greeter | cups | flatpak | fwupd-refresh | geoclue | messagebus | \
      nm-iodine | nm-openvpn | nscd | polkituser | qemu-libvirtd | libvirtd | rpc | rtkit | \
      wpa_supplicant | adm | audio | cdrom | clock | dialout | disk | floppy | gamemode | input | \
      keys | kmem | kvm | lp | lpadmin | networkmanager | pipewire | render | resolvconf | sgx | \
      shadow | tape | tty | utmp | uucp | video)
      return 1
      ;;
  esac
}

# Nom de machine : minuscules, chiffres et tirets (pas au début ni à la fin), 63 au plus.
machine_valide() {
  [[ "$1" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] && [ "$1" != "localhost" ]
}

#==========================================
# Matériel
#==========================================

# "0000:01:00.0 VGA compatible controller..." → "PCI:1@0:0:0"
# (lspci donne l'adresse en hexadécimal, NixOS la veut en décimal).
bus_id() {
  local adr="${1%% *}" dom bus dev fn
  dom="${adr%%:*}"
  adr="${adr#*:}"
  bus="${adr%%:*}"
  adr="${adr#*:}"
  dev="${adr%%.*}"
  fn="${adr#*.}"
  printf 'PCI:%d@%d:%d:%d' "$((16#$bus))" "$((16#$dom))" "$((16#$dev))" "$((16#$fn))"
}

# Remplit NVIDIA_CONF (lignes NVIDIA de machine.nix, vide si aucune)
# et CARTE (phrase qui décrit la carte graphique pour l'écran).
# Entrées : $1 = sortie de « lspci -D -nn », $2 = type de châssis (DMI).
detecter_nvidia() {
  local lspci_sortie="$1" chassis="$2" cartes nv igpu puce legacy portable=0
  NVIDIA_CONF=""

  cartes="$(grep -E 'VGA compatible controller|3D controller|Display controller' <<<"$lspci_sortie" || true)"
  nv="$(grep -F '[10de:' <<<"$cartes" | head -n 1 || true)"
  if [ -z "$nv" ]; then
    CARTE="rien à installer"
    return 0
  fi

  # Nom de code de la puce, ex. « GP104 » pour une GTX 1070.
  puce="$(sed -nE 's/.*NVIDIA Corporation ([A-Z]+[0-9]+[A-Z]*).*/\1/p' <<<"$nv")"
  case "$puce" in
    GM* | GP* | GV*)
      legacy=true # GTX 9xx / 10xx (Maxwell, Pascal, Volta) : pilote 580
      ;;
    GK* | GF* | GT* | G[0-9]* | NV*)
      CARTE="NVIDIA ancienne, pilote libre"
      return 0
      ;;
    *)
      legacy=false # RTX, GTX 16xx et plus récentes (ou carte trop récente pour être connue)
      ;;
  esac

  # Portable : types de châssis DMI 8, 9, 10, 14, 31, 32.
  case "$chassis" in 8 | 9 | 10 | 14 | 31 | 32) portable=1 ;; esac
  igpu="$(grep -E '\[(8086|1002):' <<<"$cartes" | head -n 1 || true)"

  NVIDIA_CONF="  palingoneos.nvidia.enable = true;   # carte NVIDIA détectée : ${puce:-modèle récent}
  palingoneos.nvidia.legacy = ${legacy};   # true = pilote 580 (GTX 9xx/10xx)
"
  if [ "$portable" = 1 ] && [ -n "$igpu" ]; then
    NVIDIA_CONF+="  palingoneos.nvidia.prime.enable = true;   # portable à deux puces graphiques
  palingoneos.nvidia.prime.nvidiaBusId = \"$(bus_id "$nv")\";
"
    if grep -qF '[8086:' <<<"$igpu"; then
      NVIDIA_CONF+="  palingoneos.nvidia.prime.intelBusId = \"$(bus_id "$igpu")\";
"
    else
      NVIDIA_CONF+="  palingoneos.nvidia.prime.amdgpuBusId = \"$(bus_id "$igpu")\";
"
    fi
    CARTE="NVIDIA de portable, pilote officiel, mode économie"
  else
    CARTE="NVIDIA, pilote officiel"
  fi
}

#==========================================
# Disque
#==========================================

# Libère le disque choisi de tout ce qui l'utilise encore : volumes LVM, partitions
# chiffrées, mémoire d'échange, montages. Exemple : l'ancien Ubuntu d'un portable,
# dont la clé USB active toute seule les volumes LVM au démarrage. Sans ça, le
# découpage échoue avec « disque actuellement utilisé ».
# Entrée : $1 = le disque (ex. /dev/nvme0n1).
liberer_disque() {
  local disque="$1" nom type reste
  swapoff "$ECHANGE" 2>/dev/null || true # reste d'un essai précédent
  umount -R "$CIBLE" 2>/dev/null || true

  # Tout ce qui est sur le disque, du plus profond (volumes) au disque lui-même
  # (tac inverse la liste de lsblk) : on détache chaque élément avant son parent.
  while read -r nom type; do
    swapoff "$nom" 2>/dev/null || true
    umount -A "$nom" 2>/dev/null || true # -A : à tous les endroits où il est monté
    case "$type" in
      lvm | crypt | dm)
        # Volume LVM ou partition chiffrée : on retire sa « projection » (device-mapper).
        dmsetup remove --retry "${nom##*/}" 2>/dev/null || true
        ;;
    esac
  done < <(lsblk -nrpo NAME,TYPE "$disque" | tac)
  udevadm settle

  # Il ne doit plus rester que le disque et ses partitions, et rien de monté.
  reste="$(lsblk -nrpo NAME,TYPE "$disque" | awk -v d="$disque" '$1 != d && $2 != "part" { print $1 }' | sort -u | xargs)"
  if [ -n "$reste" ]; then
    stop "le disque est encore utilisé par : $reste. Redémarrez sur la clé et recommencez."
  fi
  if lsblk -nrpo MOUNTPOINTS "$disque" | grep -q .; then
    stop "une partition du disque est encore utilisée. Redémarrez sur la clé et recommencez."
  fi

  # Efface les signatures des anciennes partitions (LVM, chiffrement, mémoire d'échange...),
  # pour que rien ne se réactive tout seul pendant la préparation.
  while read -r nom type; do
    if [ "$type" = part ]; then wipefs -af "$nom" >/dev/null 2>&1 || true; fi
  done < <(lsblk -nrpo NAME,TYPE "$disque")
  udevadm settle
}

# Le fichier matériel doit désigner les deux partitions par leurs VRAIS identifiants,
# lus directement sur le disque (blkid -p, sans passer par un cache).
# Sinon, nixos-generate-config peut reprendre l'identifiant d'une ANCIENNE partition,
# resté en mémoire depuis l'ancien contenu du disque : l'ordinateur installé ne trouve
# alors plus sa partition de démarrage (« Timed out waiting for device /dev/disk/by-uuid/... »).
# Entrées : $1 = hardware-configuration.nix, $2 = partition BOOT, $3 = partition système.
corriger_identifiants() {
  local fichier="$1" boot="$2" racine="$3" id_boot id_racine
  id_boot="$(blkid -p -s UUID -o value "$boot" || true)"
  id_racine="$(blkid -p -s UUID -o value "$racine" || true)"
  if [ -z "$id_boot" ] || [ -z "$id_racine" ]; then
    stop "impossible de lire l'identifiant des partitions."
  fi
  # Dans le bloc de « / » puis dans celui de « /boot » (jusqu'à la ligne fsType),
  # remplace le périphérique écrit, quel qu'il soit, par le bon identifiant.
  sed -i -E \
    -e '/^ *fileSystems\."\/" =/,/fsType/ s|device = "[^"]*"|device = "/dev/disk/by-uuid/'"$id_racine"'"|' \
    -e '/^ *fileSystems\."\/boot" =/,/fsType/ s|device = "[^"]*"|device = "/dev/disk/by-uuid/'"$id_boot"'"|' \
    "$fichier"
  if ! grep -qF "device = \"/dev/disk/by-uuid/$id_racine\"" "$fichier" ||
    ! grep -qF "device = \"/dev/disk/by-uuid/$id_boot\"" "$fichier"; then
    stop "le fichier matériel n'a pas pu être vérifié ($fichier)."
  fi
}

#==========================================
# Étapes (communes au mode texte et à l'interface)
#==========================================

# Disques où l'on peut installer : tous sauf la clé USB de démarrage et la mémoire zram.
# Une ligne par disque : chemin, taille lisible, taille en octets, modèle (séparés par des tabulations).
lister_disques() {
  local usb="" source_iso d
  source_iso="$(findmnt -no SOURCE /iso 2>/dev/null || true)"
  if [ -n "$source_iso" ]; then
    usb="$(lsblk -no PKNAME "$source_iso" 2>/dev/null | head -n 1 || true)"
  fi
  while read -r d; do
    printf '%s\t%s\t%s\t%s\n' "$d" "$(lsblk -dno SIZE "$d" | xargs)" \
      "$(lsblk -bdno SIZE "$d" | xargs)" "$(lsblk -dno MODEL "$d" | xargs)"
  done < <(lsblk -dpno NAME,TYPE | awk '$2 == "disk" { print $1 }' | grep -v -e '^/dev/zram' -e "^/dev/${usb:-AUCUN}\$" || true)
}

# Découpe, formate et monte le disque dans /mnt. Fixe BOOT et RACINE.
etape_preparer() {
  local disque="$1" parts verrou attente
  liberer_disque "$disque"

  # VERROU sur le disque pendant le découpage et le formatage.
  # Sans lui, le système (udev) relit le disque en arrière-plan juste après le
  # découpage, recrée les partitions… et peut effacer le formatage en cours.
  # Avec le verrou, il attend qu'on ait fini.
  exec {verrou}<"$disque"
  flock -x "$verrou"

  wipefs -af "$disque" >/dev/null
  # Table GPT : 1 Go pour le démarrage (UEFI), le reste pour le système.
  sfdisk --quiet --wipe always "$disque" <<'EOF'
label: gpt
size=1GiB, type=U, name="BOOT"
type=L, name="PALINGONEOS"
EOF
  partx -u "$disque" 2>/dev/null || true # fait relire la nouvelle table au noyau
  mapfile -t parts < <(lsblk -lnpo NAME,TYPE "$disque" | awk '$2 == "part" { print $1 }')
  [ "${#parts[@]}" -eq 2 ] || stop "le disque n'a pas pu être préparé correctement."
  BOOT="${parts[0]}"
  RACINE="${parts[1]}"
  # Attend (10 s au plus) que les deux partitions soient utilisables.
  for attente in $(seq 1 20); do
    if [ -b "$BOOT" ] && [ -b "$RACINE" ]; then break; fi
    sleep 0.5
  done
  if ! [ -b "$BOOT" ] || ! [ -b "$RACINE" ]; then
    stop "le disque n'a pas pu être préparé correctement ($attente essais)."
  fi
  # Efface ce qui pourrait rester de l'ancien contenu au début des nouvelles partitions.
  wipefs -af "$BOOT" "$RACINE" >/dev/null
  mkfs.fat -F 32 -n BOOT "$BOOT" >/dev/null
  mkfs.ext4 -F -q -L palingoneos "$RACINE"
  sync

  # Fin du verrou : le système peut relire le disque, tout est déjà écrit.
  flock -u "$verrou"
  exec {verrou}<&-
  udevadm settle

  # Vérification avant d'aller plus loin.
  [ "$(blkid -p -s TYPE -o value "$RACINE" || true)" = "ext4" ] || stop "le disque n'a pas pu être préparé correctement ($RACINE)."
  [ "$(blkid -p -s TYPE -o value "$BOOT" || true)" = "vfat" ] || stop "le disque n'a pas pu être préparé correctement ($BOOT)."
  mount -t ext4 "$RACINE" "$CIBLE"
  mkdir -p "$CIBLE/boot"
  mount -t vfat -o fmask=0077,dmask=0077 "$BOOT" "$CIBLE/boot"
}

# Fichier matériel et carte graphique. Entrées : BOOT, RACINE. Fixe NVIDIA_CONF et CARTE.
etape_materiel() {
  mkdir -p "$LOCAL"
  # Fait mettre à jour la liste des identifiants de partitions (/dev/disk/by-uuid)
  # avant que nixos-generate-config ne la lise.
  udevadm trigger --action=change "$BOOT" "$RACINE" 2>/dev/null || true
  udevadm settle
  nixos-generate-config --root "$CIBLE" --show-hardware-config >"$LOCAL/hardware-configuration.nix" 2>/dev/null
  corriger_identifiants "$LOCAL/hardware-configuration.nix" "$BOOT" "$RACINE"
  detecter_nvidia "$(lspci -D -nn)" "$(cat /sys/class/dmi/id/chassis_type 2>/dev/null || echo 0)"
}

# machine.nix. Entrées : $1 nom affiché, $2 identifiant, $3 nom de la machine, NVIDIA_CONF.
etape_compte() {
  local nom="$1" identifiant="$2" machine="$3"
  {
    printf "# Réglages propres à CETTE machine, créés par l'installateur PalinGoneOS le %s.\n" "$(date +%d/%m/%Y)"
    printf '# Les mises à jour ne modifient jamais ce fichier.\n'
    printf '{\n'
    printf '  palingoneos.utilisateur.identifiant = "%s";   # nom du compte (terminal, /home/%s)\n' "$identifiant" "$identifiant"
    printf '  palingoneos.utilisateur.nom = "%s";   # nom affiché à la connexion\n' "$nom"
    printf '  networking.hostName = "%s";   # nom de la machine sur le réseau\n' "$machine"
    printf '%s' "$NVIDIA_CONF"
    printf '}\n'
  } >"$LOCAL/machine.nix"
}

# Dernière version publiée de PalinGoneOS, dans /mnt/etc/nixos. Fixe VERSION.
etape_telecharger() {
  rm -rf "$CIBLE/etc/nixos"
  git clone --quiet "$DEPOT" "$CIBLE/etc/nixos"
  VERSION="$(git -C "$CIBLE/etc/nixos" tag --list 'v*' | grep -E '^v([0-9]+\.[0-9]{2}|[0-9]+\.[0-9]+\.[0-9]+)$' | sort -V | tail -n 1 || true)"
  [ -n "$VERSION" ] || stop "impossible de trouver une version de PalinGoneOS à télécharger."
  git -C "$CIBLE/etc/nixos" -c advice.detachedHead=false checkout --quiet "$VERSION"
}

# L'installation elle-même. Les options en plus ($@) vont à nixos-install
# (l'interface ajoute --log-format internal-json pour suivre la progression).
etape_installer() {
  # La configuration est lue depuis la clé USB pendant l'installation :
  # on lui montre le dossier local de la NOUVELLE machine.
  if [ -e /etc/palingoneos-local ] && [ ! -L /etc/palingoneos-local ]; then
    stop "la clé USB contient déjà un dossier /etc/palingoneos-local."
  fi
  ln -sfn "$LOCAL" /etc/palingoneos-local
  # Mémoire de secours : Nix a besoin de plus de 4 Go de mémoire pour installer
  # PalinGoneOS. Sans elle, sur un ordinateur avec peu de RAM, Linux arrête Nix
  # en plein milieu (« Out of memory »). Fichier de 8 Go sur le nouveau disque,
  # créé APRÈS la détection du matériel (sinon il serait noté dans la configuration)
  # et supprimé à la fin.
  if [ ! -e "$ECHANGE" ]; then
    fallocate -l 8G "$ECHANGE"
    chmod 600 "$ECHANGE"
    mkswap "$ECHANGE" >/dev/null
  fi
  swapon "$ECHANGE" 2>/dev/null || true # déjà active si l'on recommence
  nixos-install --impure --no-root-passwd --no-channel-copy "$@" --flake "$CIBLE/etc/nixos#palingoneos"
  swapoff "$ECHANGE"
  rm -f "$ECHANGE" /etc/palingoneos-local
}

#==========================================
# Installation
#==========================================
main_texte() {
  set -E
  trap 'sur_erreur $LINENO' ERR

  [ "$(id -u)" -eq 0 ] || stop "il faut lancer l'installation avec la commande : sudo palingoneos-install"
  if ! [ -d /sys/firmware/efi ]; then
    stop "la clé n'a pas démarré en mode UEFI. Redémarrez l'ordinateur et, dans le menu
           de démarrage, choisissez l'entrée de la clé qui commence par « UEFI »."
  fi

  #------------------------------------------
  ecran
  info "Bienvenue ! Cet assistant va installer PalinGoneOS sur cet ordinateur,"
  info "en 7 étapes."
  echo
  info "Avant de commencer, vérifiez que :"
  info "  - l'ordinateur est branché sur secteur ;"
  info "  - vous pouvez vous connecter à Internet (câble ou Wi-Fi) ;"
  info "  - le disque ne contient plus rien d'important : il sera entièrement effacé."
  echo
  pause "Appuyez sur Entrée pour commencer..."

  #------------------------------------------
  while ! git ls-remote --tags "$DEPOT" >/dev/null 2>&1; do
    ecran "Étape 1/7 - Connexion à Internet"
    attention "Cet ordinateur n'est pas connecté à Internet."
    echo
    info "  - Avec un câble : branchez-le, puis appuyez sur Entrée."
    info "  - En Wi-Fi : appuyez sur Entrée, choisissez votre réseau avec les"
    info "    flèches, validez avec Entrée, tapez le mot de passe du Wi-Fi,"
    info "    puis quittez avec Échap."
    echo
    pause
    nmtui connect || true
  done
  fait "Connexion à Internet"

  #------------------------------------------
  ecran "Étape 2/7 - Choix du disque"
  local disques n disque taille octets go
  mapfile -t disques < <(lister_disques | cut -f1)
  [ "${#disques[@]}" -gt 0 ] || stop "aucun disque n'a été trouvé sur cet ordinateur."

  info "Disques trouvés (la clé USB n'apparaît pas dans la liste) :"
  for n in "${!disques[@]}"; do
    printf '  %d) %s   %s   %s\n' "$((n + 1))" "${disques[$n]}" \
      "$(lsblk -dno SIZE "${disques[$n]}" | xargs)" "$(lsblk -dno MODEL "${disques[$n]}" | xargs)"
  done
  echo
  while true; do
    read -rp "Sur quel disque installer PalinGoneOS ? Tapez son numéro : " n
    if [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#disques[@]}" ]; then break; fi
    info "Ce numéro n'est pas dans la liste."
  done
  disque="${disques[$((n - 1))]}"
  taille="$(lsblk -dno SIZE "$disque" | xargs)"

  octets="$(lsblk -bdno SIZE "$disque" | xargs)"
  go=$((octets / 1000 / 1000 / 1000))
  [ "$go" -ge 64 ] || stop "ce disque est trop petit ($go Go). Il en faut au moins 64."
  if [ "$go" -lt 120 ]; then
    echo
    attention "Ce disque fait $go Go. C'est suffisant, mais 128 Go ou plus sont conseillés"
    attention "pour avoir de la place lors des mises à jour."
  fi

  echo
  info "Voici ce que contient actuellement $disque :"
  lsblk -o NAME,SIZE,FSTYPE,LABEL "$disque"
  echo
  attention "ATTENTION : tout ce qui se trouve sur $disque va être effacé définitivement."
  local confirmation
  read -rp "Pour confirmer, tapez EFFACER en majuscules : " confirmation
  [ "$confirmation" = "EFFACER" ] || annuler
  fait "Disque choisi : $disque ($taille)"

  #------------------------------------------
  ecran "Étape 3/7 - Préparation du disque"
  info "Préparation en cours..."
  etape_preparer "$disque"
  fait "Disque préparé"

  #------------------------------------------
  ecran "Étape 4/7 - Détection du matériel"
  info "Détection en cours..."
  etape_materiel
  fait "Matériel détecté"
  fait "Carte graphique : $CARTE"

  #------------------------------------------
  ecran "Étape 5/7 - Votre compte"
  local nom identifiant machine proposition
  # Nom affiché
  while true; do
    read -rp "Quel nom afficher sur l'écran de connexion ? (par exemple : Dylan, Papa) : " nom
    nom="${nom:-PalinGone}"
    if nom_valide "$nom"; then break; fi
    info "Ce nom contient un caractère non accepté. Utilisez des lettres, des chiffres,"
    info "des espaces, des apostrophes, des points ou des tirets."
  done
  # Identifiant
  proposition="$(identifiant_depuis "$nom")"
  identifiant_valide "$proposition" || proposition="utilisateur"
  echo
  info "L'identifiant est le nom technique du compte : celui du dossier personnel"
  info "(/home/...) et du terminal. En minuscules, sans accent ni espace."
  while true; do
    read -rp "Identifiant (Entrée pour garder « $proposition ») : " identifiant
    identifiant="${identifiant:-$proposition}"
    if identifiant_valide "$identifiant"; then break; fi
    info "Cet identifiant n'est pas possible. Utilisez des minuscules, des chiffres,"
    info "des tirets, en commençant par une lettre (pas de nom réservé comme « root »)."
  done
  # Nom de la machine
  proposition="pc-${identifiant//_/-}"
  proposition="${proposition:0:63}"
  echo
  info "Le nom de la machine sert à la reconnaître sur le réseau"
  info "(imprimante, partage de fichiers...)."
  while true; do
    read -rp "Nom de la machine (Entrée pour garder « $proposition ») : " machine
    machine="${machine:-$proposition}"
    if machine_valide "$machine"; then break; fi
    info "Ce nom n'est pas possible. Utilisez des minuscules, des chiffres et des tirets"
    info "(pas de tiret au début ni à la fin)."
  done
  etape_compte "$nom" "$identifiant" "$machine"
  fait "Compte : $nom (identifiant : $identifiant)"
  fait "Nom de la machine : $machine"

  #------------------------------------------
  ecran "Étape 6/7 - Téléchargement de PalinGoneOS"
  info "Recherche de la dernière version..."
  etape_telecharger
  fait "PalinGoneOS $VERSION téléchargé"

  #------------------------------------------
  ecran "Étape 7/7 - Installation"
  info "L'installation commence. Elle peut durer de 30 minutes à plus d'une heure,"
  info "selon la vitesse de votre connexion."
  attention "Laissez l'ordinateur allumé et branché jusqu'à la fin."
  echo
  etape_installer
  fait "Logiciels installés"

  #------------------------------------------
  ecran "Mot de passe"
  info "Choisissez maintenant le mot de passe de votre compte. Il vous sera demandé"
  info "pour vous connecter et pour les réglages importants."
  info "Rien ne s'affiche pendant que vous tapez : c'est normal."
  echo
  until nixos-enter --root "$CIBLE" -c "passwd $identifiant"; do
    echo
    attention "Les deux mots de passe ne sont pas identiques. Recommencez."
    echo
  done
  fait "Mot de passe choisi"

  umount -R "$CIBLE"
  ecran "C'est terminé !"
  info "PalinGoneOS est installé."
  echo
  pause "Retirez la clé USB, puis appuyez sur Entrée : l'ordinateur va redémarrer."
  systemctl reboot
}

#==========================================
# Les étapes une par une (appelées par l'interface)
#==========================================
# Ce qu'une étape transmet aux suivantes (partitions, carte graphique).
garder() { mkdir -p "$ETAT" && printf '%s=%q\n' "$1" "$2" >>"$ETAT/etat"; }
reprendre() {
  # shellcheck source=/dev/null
  if [ -f "$ETAT/etat" ]; then . "$ETAT/etat"; fi
}

etape() {
  set -E
  trap 'sur_erreur $LINENO' ERR
  local quoi="$1"
  shift
  case "$quoi" in
    verifier)
      [ "$(id -u)" -eq 0 ] || stop "il faut lancer l'installation avec la commande : sudo palingoneos-install"
      [ -d /sys/firmware/efi ] || stop "la clé n'a pas démarré en mode UEFI. Redémarrez l'ordinateur et, dans le menu de démarrage, choisissez l'entrée de la clé qui commence par « UEFI »."
      ;;
    internet)
      # Code de sortie : 0 = connecté, 1 = pas d'Internet (sans message d'erreur).
      if git ls-remote --tags "$DEPOT" >/dev/null 2>&1; then exit 0; else exit 1; fi
      ;;
    disques)
      lister_disques
      ;;
    contenu)
      lsblk -o NAME,SIZE,FSTYPE,LABEL "$1"
      ;;
    valider)
      # Code de sortie : 0 = accepté, 1 = refusé (sans message d'erreur).
      local ok=1
      case "$1" in
        nom) if nom_valide "$2"; then ok=0; fi ;;
        identifiant) if identifiant_valide "$2"; then ok=0; fi ;;
        machine) if machine_valide "$2"; then ok=0; fi ;;
      esac
      exit "$ok"
      ;;
    proposer-identifiant)
      local p
      p="$(identifiant_depuis "$1")"
      identifiant_valide "$p" || p="utilisateur"
      printf '%s\n' "$p"
      ;;
    preparer)
      rm -rf "$ETAT"
      etape_preparer "$1"
      garder BOOT "$BOOT"
      garder RACINE "$RACINE"
      ;;
    materiel)
      reprendre
      etape_materiel
      garder NVIDIA_CONF "$NVIDIA_CONF"
      printf 'CARTE=%s\n' "$CARTE"
      ;;
    compte)
      reprendre
      etape_compte "$1" "$2" "$3"
      ;;
    telecharger)
      etape_telecharger
      printf 'VERSION=%s\n' "$VERSION"
      ;;
    installer)
      etape_installer "$@"
      ;;
    motdepasse)
      # Le mot de passe arrive sur l'entrée standard (jamais en argument : il serait visible).
      local mdp
      IFS= read -r mdp
      printf '%s:%s\n' "$1" "$mdp" | nixos-enter --root "$CIBLE" -c "chpasswd" >/dev/null
      ;;
    terminer)
      umount -R "$CIBLE"
      ;;
    *)
      stop "étape inconnue : $quoi"
      ;;
  esac
}

if [ "$#" -eq 0 ] || [ "$1" = texte ]; then
  main_texte
else
  etape "$@"
fi
