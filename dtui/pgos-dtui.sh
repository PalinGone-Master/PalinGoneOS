# shellcheck shell=bash
# pgos-dtui — le bureau en mode texte de PalinGoneOS. Voir : man pgos-dtui
#
# Sans argument : ouvre le bureau (ou le retrouve s'il est déjà ouvert).
# Les autres arguments servent au bureau lui-même : chaque onglet lance son application
# avec le thème PalinGoneOS.

DTUI="@DTUI@"
SESSION="pgos-dtui"
# Réglages des applications du bureau, à part de leurs réglages habituels :
# ouvrir mc ou btop en dehors du bureau ne change pas d'apparence.
REGLAGES="${XDG_CONFIG_HOME:-$HOME/.config}/pgos-dtui"

# Couleurs (256 couleurs : fonctionne aussi sur un écran texte basique).
VIOLET=$'\e[38;5;133m'
LILAS=$'\e[38;5;182m'
GRAS=$'\e[1m'
NORMAL=$'\e[0m'

aide() {
  cat <<EOF
pgos-dtui : le bureau en mode texte de PalinGoneOS.

  pgos-dtui             ouvre le bureau (ou le retrouve s'il est déjà ouvert)
  pgos-dtui fermer      ferme complètement le bureau et ses applications
  pgos-dtui aide        affiche cette aide

Aide complète : man pgos-dtui
EOF
}

# L'aide affichée dans l'onglet Accueil.
aide_ecran() {
  clear
  cat <<EOF

  ${VIOLET}${GRAS}pgos-dtui${NORMAL}  ${LILAS}le bureau en mode texte de PalinGoneOS${NORMAL}

  ${VIOLET}${GRAS}À LA SOURIS${NORMAL}
    Clic sur un onglet, en haut ....... changer d'application
    Clic dans un cadre ................ le choisir
    Molette ........................... faire défiler
    Clic droit ........................ menu (nouveau cadre, fermer...)
    Double-clic sur le titre d'un cadre  plein écran / normal

  ${VIOLET}${GRAS}AU CLAVIER${NORMAL}
    Alt + ← →  ......... cadre ou onglet voisin
    Alt + ↑ ↓  ......... cadre du dessus, du dessous
    Alt + n ............ nouveau terminal
    Alt + f ............ montrer / cacher les fenêtres flottantes
    Ctrl + g ........... raccourcis du bureau (barre du bas),
                         Échap pour revenir
    Ctrl + g, Ctrl + q . quitter le bureau
    Ctrl + glisser ..... dessiner une fenêtre flottante

  ${VIOLET}${GRAS}UNE APPLICATION EST FERMÉE ?${NORMAL}
    Entrée la relance, Échap ouvre un terminal à sa place.

  ${VIOLET}${GRAS}DANS LE TERMINAL${NORMAL}
    nmtui .............. Wi-Fi et réseau
    bluetuith .......... Bluetooth
    pgos-version ....... version de PalinGoneOS
    man pgos-dtui ...... aide complète

  ${VIOLET}${GRAS}ÉCRAN DE SECOURS${NORMAL}
    Ctrl+Alt+F8 ........ ce bureau, même sans affichage graphique
    Ctrl+Alt+F1 ........ retour à COSMIC

EOF
  # L'aide reste affichée (le cadre ne se ferme pas).
  exec sleep infinity
}

# Le bureau est-il déjà ouvert (par exemple dans un autre terminal, ou laissé ouvert) ?
session_ouverte() {
  local sessions
  sessions="$(zellij list-sessions --no-formatting --short 2>/dev/null || true)"
  grep -qxF "$SESSION" <<<"$sessions"
}

case "${1:-}" in
  "")
    if [ -n "${ZELLIJ:-}" ]; then
      echo "Vous êtes déjà dans le bureau pgos-dtui."
      exit 0
    fi
    # --config-dir : sans lui, au tout premier lancement (pas encore de ~/.config/zellij),
    # Zellij se croit « installé de neuf » et ouvre un seul onglet au lieu des nôtres.
    if session_ouverte; then
      exec zellij --config "$DTUI/config.kdl" --config-dir "$DTUI" attach "$SESSION"
    fi
    exec zellij --config "$DTUI/config.kdl" --config-dir "$DTUI" --session "$SESSION" --new-session-with-layout "$DTUI/bureau.kdl"
    ;;

  fermer)
    if session_ouverte; then
      zellij kill-session "$SESSION"
      echo "Bureau pgos-dtui fermé."
    else
      echo "Le bureau pgos-dtui n'est pas ouvert."
    fi
    ;;

  aide | -h | --help)
    aide
    ;;

  # --- Les onglets du bureau ---
  aide-ecran)
    aide_ecran
    ;;

  fichiers)
    exec mc --skin="$DTUI/mc-palingoneos.ini" "$HOME"
    ;;

  calculette)
    clear
    echo "${VIOLET}${GRAS}Calculette${NORMAL}  ${LILAS}ex. : 250 * 18%   |   1250 - 15%   |   6 ft to cm   |   q pour quitter${NORMAL}"
    echo
    exec qalc
    ;;

  notes)
    mkdir -p "$REGLAGES/micro/colorschemes"
    # Le thème est remis à jour à chaque fois ; les réglages ne sont créés qu'une fois
    # (on peut ensuite les changer dans micro).
    install -m 644 "$DTUI/micro-palingoneos.micro" "$REGLAGES/micro/colorschemes/palingoneos.micro"
    if [ ! -f "$REGLAGES/micro/settings.json" ]; then
      install -m 644 "$DTUI/micro-settings.json" "$REGLAGES/micro/settings.json"
    fi
    if [ -d "$HOME/Documents" ]; then
      notes="$HOME/Documents/Notes.txt"
    else
      notes="$HOME/Notes.txt"
    fi
    MICRO_TRUECOLOR=1 exec micro -config-dir "$REGLAGES/micro" "$notes"
    ;;

  agenda)
    mkdir -p "$REGLAGES/calcurse"
    if [ ! -f "$REGLAGES/calcurse/conf" ]; then
      install -m 644 "$DTUI/calcurse-conf" "$REGLAGES/calcurse/conf"
    fi
    # -C : réglages du bureau ; l'agenda lui-même reste à sa place habituelle.
    exec calcurse -C "$REGLAGES/calcurse"
    ;;

  systeme)
    mkdir -p "$REGLAGES/btop/themes"
    install -m 644 "$DTUI/btop-palingoneos.theme" "$REGLAGES/btop/themes/palingoneos.theme"
    if [ ! -f "$REGLAGES/btop/btop.conf" ]; then
      install -m 644 "$DTUI/btop.conf" "$REGLAGES/btop/btop.conf"
    fi
    XDG_CONFIG_HOME="$REGLAGES" exec btop
    ;;

  *)
    echo "pgos-dtui : « $1 » inconnu." >&2
    aide >&2
    exit 1
    ;;
esac
