#!/usr/bin/env bash
# PalinGoneOS — passe à la version suivante et prépare ses nouveautés.
#
#   bash .github/ci/monter-version.sh configuration.nix "phrase"              31.01 → 31.02
#   bash .github/ci/monter-version.sh --majeure configuration.nix "phrase"    31.07 → 32.01
#
# 1. Change le numéro dans configuration.nix (format « série.numéro », ex. 31.02 :
#    le second nombre a toujours deux chiffres).
# 2. Ajoute en haut de NOUVEAUTES.md (à côté de configuration.nix) une section
#    « ## 31.02 — 15 janvier 2027 » avec la phrase. C'est ce texte que le Centre de
#    maintenance affiche avant la mise à jour : on peut le compléter avant de publier.
# 3. Affiche la nouvelle version (pour V=$(…)).
#
# Utilisé aussi par la mise à jour automatique (.github/workflows/maj-nixpkgs.yml).
set -euo pipefail

majeure=0
if [ "${1:-}" = "--majeure" ]; then
  majeure=1
  shift
fi

fichier="${1:-configuration.nix}"
phrase="${2:-Mise à jour de PalinGoneOS.}"
nouveautes="$(dirname "$fichier")/NOUVEAUTES.md"

actuelle="$(sed -nE 's/^ *palingoneos\.version = "([0-9.]+)";.*/\1/p' "$fichier")"
if ! [[ "$actuelle" =~ ^([0-9]+)\.([0-9]{2})$ ]]; then
  echo "Version introuvable ou au mauvais format dans $fichier (attendu : 31.01, trouvé : « $actuelle »)" >&2
  exit 1
fi
serie="$((10#${BASH_REMATCH[1]}))"
numero="$((10#${BASH_REMATCH[2]}))"

if [ "$majeure" = 1 ]; then
  serie=$((serie + 1))
  numero=1
else
  numero=$((numero + 1))
  if [ "$numero" -gt 99 ]; then
    echo "La série $serie est pleine (99 versions) : utilisez --majeure pour passer à $((serie + 1)).01" >&2
    exit 1
  fi
fi
nouvelle="$(printf '%d.%02d' "$serie" "$numero")"

# La phrase sert aussi de commentaire : une seule ligne, sans guillemets qui casseraient le fichier.
commentaire="${phrase//$'\n'/ }"
commentaire="${commentaire//\"/\'}"
commentaire="$(printf '%s' "$commentaire" | sed -e 's/[\&|]/\\&/g')"
sed -i -E "s|^( *)palingoneos\.version = \"$actuelle\";.*|\1palingoneos.version = \"$nouvelle\";   # $commentaire|" "$fichier"
grep -q "palingoneos.version = \"$nouvelle\";" "$fichier" || {
  echo "La version n'a pas pu être modifiée" >&2
  exit 1
}

# Date en français, sans dépendre des langues installées sur la machine.
mois=(janvier février mars avril mai juin juillet août septembre octobre novembre décembre)
jour="$((10#$(date +%d)))"
[ "$jour" = 1 ] && jour="1er"
date_fr="$jour ${mois[$((10#$(date +%m) - 1))]} $(date +%Y)"

# Nouvelle section, juste avant la première section existante (ou à la fin du fichier).
if [ ! -f "$nouveautes" ]; then
  printf '# Nouveautés de PalinGoneOS\n' >"$nouveautes"
fi
section="$(printf '## %s — %s\n\n%s\n' "$nouvelle" "$date_fr" "$phrase")"
SECTION="$section" awk '
  BEGIN { section = ENVIRON["SECTION"] }
  !fait && /^## / { print section; print ""; fait = 1 }
  { print }
  END { if (!fait) { print ""; print section } }
' "$nouveautes" >"$nouveautes.tmp"
mv "$nouveautes.tmp" "$nouveautes"

echo "$nouvelle"
