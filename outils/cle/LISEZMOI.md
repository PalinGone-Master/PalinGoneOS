# Outil « clé d'installation » de PalinGoneOS

Crée la clé USB d'installation de PalinGoneOS depuis **Windows, macOS ou Linux**, avec la
même présentation que l'installateur (logo, heure, étapes, barre de progression) :

1. télécharge la dernière image publiée sur GitHub et vérifie son empreinte (SHA-256) ;
   un téléchargement coupé reprend là où il s'était arrêté, et une image déjà téléchargée
   n'est pas retéléchargée ;
2. liste les clés USB branchées (seulement les disques USB) ;
3. écrit l'image sur la clé choisie, après confirmation ;
4. relit toute la clé pour vérifier qu'elle est intacte, puis l'éjecte.

## Où le trouver

Page GitHub du projet → **Releases** → **Clé d'installation de PalinGoneOS** :

| Système | Fichier | Comment le lancer |
| --- | --- | --- |
| Windows | `PalinGoneOS-Cle-Windows.exe` | double-clic, puis « Oui » quand Windows demande les droits administrateur |
| macOS (puce Apple) | `PalinGoneOS-Cle-macOS` | dans le Terminal : `chmod +x PalinGoneOS-Cle-macOS` puis `./PalinGoneOS-Cle-macOS` |
| Linux | `PalinGoneOS-Cle-Linux` | dans un terminal : `chmod +x PalinGoneOS-Cle-Linux` puis `./PalinGoneOS-Cle-Linux` |
| PalinGoneOS / NixOS | — | `nix run github:PalinGone-Master/PalinGoneOS#cle` |

Le mot de passe (macOS, Linux) ou l'accord administrateur (Windows) est demandé : écrire
sur une clé USB l'exige.

L'outil n'est pas « signé » (c'est payant chez Apple et Microsoft), donc :

- **Windows** affiche « Windows a protégé votre ordinateur » : cliquer sur
  « Informations complémentaires », puis « Exécuter quand même » ;
- **macOS** refuse de l'ouvrir : dans le Terminal, taper une fois
  `xattr -d com.apple.quarantine PalinGoneOS-Cle-macOS`.

## Comment c'est fabriqué

Le workflow `.github/workflows/cle-usb.yml` reconstruit l'image et les trois outils à chaque
changement de `installer/` ou de `outils/cle/`, et les dépose dans la publication
« installateur » (toujours la même adresse de téléchargement).

La présentation commune est dans `installer/ui/palingone_tui.py`.

## Essayer sans rien risquer

    PGOS_SIMULATION=1 python3 outils/cle/palingoneos_cle.py

(démonstration complète : rien n'est téléchargé ni écrit).
