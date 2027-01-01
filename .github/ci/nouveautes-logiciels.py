#!/usr/bin/env python3
"""PalinGoneOS — écrit les nouveautés d'une mise à jour automatique des logiciels.

    python3 .github/ci/nouveautes-logiciels.py NOUVEAUTES.md ANCIEN_REV NOUVEAU_REV

Compare, entre deux versions de nixpkgs, les numéros des logiciels que la famille
connaît (Firefox, Chrome, Steam…), puis remplace le texte de la section la plus
récente de NOUVEAUTES.md (créée juste avant par monter-version.sh) par un petit
texte lisible :

    Vos logiciels passent à leurs dernières versions, avec tous les correctifs de sécurité.

    - Firefox 146.0 → 147.0
    - Steam 1.0.0.85 → 1.0.0.86

Utilisé par .github/workflows/maj-nixpkgs.yml. Sans Nix ou sans réseau, la liste est
simplement omise : la mise à jour n'est jamais bloquée pour ça.
"""

import json
import re
import subprocess
import sys

# (nom affiché, attribut nixpkgs) — dans l'ordre d'affichage.
LOGICIELS = [
    ("Firefox", "firefox"),
    ("Google Chrome", "google-chrome"),
    ("Thunderbird", "thunderbird"),
    ("LibreOffice", "libreoffice"),
    ("VLC", "vlc"),
    ("Steam", "steam"),
    ("Discord", "discord"),
    ("Kdenlive", "kdePackages.kdenlive"),
    ("KeePassXC", "keepassxc"),
    ("Bureau COSMIC", "cosmic-comp"),
    ("Pilotes graphiques (Mesa)", "mesa"),
    ("Noyau Linux", "linuxPackages.kernel"),
]

INTRO = "Vos logiciels passent à leurs dernières versions, avec tous les correctifs de sécurité."
RIEN = "Des correctifs de sécurité et de petites améliorations, un peu partout dans le système."
FIN = "Rien à faire de votre côté : lancez la mise à jour, et laissez l'ordinateur branché."


def versions(rev: str) -> dict:
    attrs = " ".join(f'"{a}"' for _, a in LOGICIELS)
    expr = f"""
      let
        pkgs = import (builtins.fetchTree {{
          type = "github"; owner = "NixOS"; repo = "nixpkgs"; rev = "{rev}";
        }}) {{ system = "x86_64-linux"; config.allowUnfree = true; }};
        lib = pkgs.lib;
        version = a:
          let r = builtins.tryEval (toString (lib.attrByPath (lib.splitString "." a) {{ }} pkgs).version or "");
          in if r.success then r.value else "";
      in lib.genAttrs [ {attrs} ] version
    """
    sortie = subprocess.run(
        ["nix", "eval", "--impure", "--json", "--expr", expr],
        capture_output=True, text=True, check=True, timeout=900,
    )
    return json.loads(sortie.stdout)


def texte(avant: dict, apres: dict) -> str:
    lignes = []
    for nom, attr in LOGICIELS:
        a, b = avant.get(attr, ""), apres.get(attr, "")
        if a and b and a != b:
            lignes.append(f"- {nom} {a} → {b}")
    if not lignes:
        return f"{RIEN}\n\n{FIN}"
    return f"{INTRO}\n\n" + "\n".join(lignes) + f"\n\n{FIN}"


def remplacer_premiere_section(chemin: str, corps: str) -> None:
    contenu = open(chemin, encoding="utf-8").read()
    # Première ligne « ## … » hors commentaire, puis tout jusqu'à la section suivante.
    sans_commentaires = re.sub(r"<!--.*?-->", lambda m: " " * len(m.group(0)), contenu, flags=re.S)
    debut = re.search(r"^## .*$", sans_commentaires, flags=re.M)
    if not debut:
        raise SystemExit(f"Aucune section « ## » dans {chemin}")
    suite = re.search(r"^## ", sans_commentaires[debut.end():], flags=re.M)
    fin = debut.end() + suite.start() if suite else len(contenu)
    nouveau = contenu[: debut.end()] + "\n\n" + corps.strip() + "\n" + ("\n" if suite else "") + contenu[fin:]
    open(chemin, "w", encoding="utf-8").write(nouveau)


def main() -> None:
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    chemin, ancien, nouveau = sys.argv[1:]
    try:
        corps = texte(versions(ancien), versions(nouveau))
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError) as e:
        detail = getattr(e, "stderr", "") or str(e)
        print(f"Liste des logiciels indisponible ({detail.strip()[:300]}) : texte simple.", file=sys.stderr)
        corps = f"{RIEN}\n\n{FIN}"
    remplacer_premiere_section(chemin, corps)
    print(corps)


if __name__ == "__main__":
    main()
