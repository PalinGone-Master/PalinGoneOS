"""PalinGoneOS — l'installateur, version chaleureuse (Textual).

En haut : le logo PalinGoneOS, l'heure et les étapes. En bas : ce que l'on fait, puis la
barre de progression. Tout le travail sur le disque est fait par le moteur
(installer/palingoneos-install.sh), appelé une étape à la fois : cette interface ne fait
que poser les questions et montrer où l'on en est.

Variables d'environnement :
  PGOS_MOTEUR      chemin du moteur (palingoneos-install-moteur)
  PGOS_ASSETS      dossier des logos (entete.ansi, logo.ansi)
  PGOS_SIMULATION  1 = démonstration sans rien toucher (pour les essais et les captures)

Codes de sortie : 0 = installé, 10 = annulé par la personne, 3 = écran trop petit pour
l'interface. Tout autre code (un plantage) : le lanceur passe au mode texte simple.
"""
from __future__ import annotations

import asyncio
import json
import os
import re
import sys
from pathlib import Path

from rich.text import Text
from textual import on, work
from textual.containers import Horizontal, Vertical
from textual.widgets import Input, OptionList, RichLog, Static
from textual.widgets.option_list import Option

# La charte commune : à côté de ce fichier, ou dans le dossier indiqué par PGOS_ASSETS.
for _dossier in (os.environ.get("PGOS_ASSETS"), str(Path(__file__).resolve().parent)):
    if _dossier and _dossier not in sys.path:
        sys.path.insert(0, _dossier)
from palingone_tui import (  # noqa: E402  (la charte commune, à côté de ce fichier)
    AppPalinGone, sans_ansi,
)

MOTEUR = os.environ.get("PGOS_MOTEUR", "palingoneos-install-moteur")
ASSETS = Path(os.environ.get("PGOS_ASSETS", Path(__file__).parent))
SIMULATION = os.environ.get("PGOS_SIMULATION") == "1"

ETAPES = [
    "Bienvenue",
    "Connexion à Internet",
    "Choix du disque",
    "Votre compte",
    "Préparation du disque",
    "Détection du matériel",
    "Téléchargement",
    "Installation",
    "Finalisation",
]
NOM_STORE = re.compile(r"/nix/store/[a-z0-9]{32}-([^'\s]+?)(?:\.drv)?'")


def en_francais(message: str) -> str:
    """Les messages les plus courants de Nix et de nixos-install, en français et sans chemins."""
    nom = NOM_STORE.search(message)
    nom = nom.group(1) if nom else ""
    if message.startswith("copying path") and nom:
        return f"Téléchargement : {nom}"
    if message.startswith("building") and nom:
        return f"Préparation : {nom}"
    traductions = {
        "installing the boot loader": "Installation du menu de démarrage…",
        "installation finished": "Installation terminée !",
        "setting up /etc": "Préparation des réglages du système…",
        "copying channel": "Copie des sources…",
        "building the flake": "Lecture de la configuration de PalinGoneOS…",
        "building the configuration": "Lecture de la configuration de PalinGoneOS…",
        "updating GRUB": "Installation du menu de démarrage…",
        "Installing for": "Installation du menu de démarrage…",
    }
    for debut, fr in traductions.items():
        if message.startswith(debut):
            return fr
    return message


# --------------------------------------------------------------------------------------
# Le moteur (ou sa simulation)
# --------------------------------------------------------------------------------------
class Moteur:
    """Appelle palingoneos-install-moteur <étape> et renvoie (code, sortie, erreur)."""

    async def lancer(self, *args: str, entree: str | None = None) -> tuple[int, str, str]:
        if SIMULATION:
            return await self._simuler(*args)
        proc = await asyncio.create_subprocess_exec(
            MOTEUR, *args,
            stdin=asyncio.subprocess.PIPE if entree is not None else asyncio.subprocess.DEVNULL,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)
        out, err = await proc.communicate(entree.encode() if entree is not None else None)
        return proc.returncode or 0, out.decode(errors="replace"), err.decode(errors="replace")

    async def suivre(self, *args: str):
        """Lance une étape longue et rend ses lignes (sortie et erreurs mêlées) au fil de l'eau.
        La dernière valeur rendue est le code de sortie (un entier)."""
        if SIMULATION:
            async for ligne in self._simuler_installation():
                yield ligne
            return
        proc = await asyncio.create_subprocess_exec(
            MOTEUR, *args, stdin=asyncio.subprocess.DEVNULL,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
        assert proc.stdout is not None
        while True:
            ligne = await proc.stdout.readline()
            if not ligne:
                break
            yield ligne.decode(errors="replace").rstrip("\n")
        yield await proc.wait()

    # --- démonstration, sans rien toucher ---
    async def _simuler(self, *args: str) -> tuple[int, str, str]:
        quoi = args[0]
        await asyncio.sleep({"preparer": 2.5, "materiel": 2.0, "telecharger": 2.5,
                             "internet": 1.0, "motdepasse": 1.0, "terminer": 0.5}.get(quoi, 0.05))
        if quoi == "disques":
            return 0, ("/dev/nvme0n1\t476,9G\t512110190592\tSAMSUNG MZVLB512HBJQ\n"
                       "/dev/sda\t931,5G\t1000204886016\tWDC WD10EZEX-00BN5A0\n"), ""
        if quoi == "contenu":
            return 0, ("NAME          SIZE FSTYPE LABEL\nnvme0n1     476,9G\n├─nvme0n1p1   512M vfat   EFI\n"
                       "└─nvme0n1p2 476,4G ext4   fedora\n"), ""
        if quoi == "proposer-identifiant":
            nom = args[1].lower()
            for a, b in (("é", "e"), ("è", "e"), ("ê", "e"), ("à", "a"), ("ç", "c"), ("ô", "o")):
                nom = nom.replace(a, b)
            p = re.sub(r"[^a-z0-9-]+", "-", nom).strip("-") or "utilisateur"
            return 0, p + "\n", ""
        if quoi == "valider":
            genre, val = args[1], args[2]
            motif = {"nom": r"^[\w '.-]{1,40}$", "identifiant": r"^[a-z][a-z0-9_-]{0,30}$",
                     "machine": r"^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$"}[genre]
            return (0 if re.match(motif, val) and val not in ("root", "admin") else 1), "", ""
        if quoi == "materiel":
            return 0, "CARTE=rien à installer\n", ""
        if quoi == "telecharger":
            return 0, "VERSION=v0.31.50\n", ""
        return 0, "", ""

    async def _simuler_installation(self):
        yield '@nix {"action":"start","id":1,"type":103,"text":""}'
        yield '@nix {"action":"start","id":2,"type":104,"text":""}'
        total = 60
        for i in range(total + 1):
            await asyncio.sleep(0.08)
            yield '@nix {"action":"result","id":1,"type":105,"fields":[%d,%d,1,0]}' % (i, total)
            if i % 6 == 0:
                nom = ["firefox-146.0", "libreoffice-25.8.4", "cosmic-comp-1.11", "linux-6.18.65",
                       "steam-1.0.0.85", "mesa-25.3.2", "gimp-3.0.8", "vlc-3.0.22", "thunderbird-146.0",
                       "flatpak-1.18.4", "pipewire-1.4.9"][i // 6 % 11]
                yield ('@nix {"action":"msg","level":1,"msg":"copying path \'/nix/store/'
                       '0123456789abcdfghijklmnpqrsvwxyz-%s\' from \'https://cache.nixos.org\'"}' % nom)
        yield "installing the boot loader..."
        yield "installation finished!"
        yield 0


# --------------------------------------------------------------------------------------
# Suivi de la progression de Nix (--log-format internal-json)
# --------------------------------------------------------------------------------------
class SuiviNix:
    COPIE, CONSTRUCTIONS = 103, 104

    def __init__(self) -> None:
        self.types: dict[int, int] = {}
        self.copies = (0, 0)
        self.constructions = (0, 0)
        self.message = ""

    def lire(self, ligne: str) -> None:
        if not ligne.startswith("@nix "):
            if sans_ansi(ligne):
                self.message = en_francais(sans_ansi(ligne))
            return
        try:
            j = json.loads(ligne[5:])
        except ValueError:
            return
        action = j.get("action")
        if action == "start":
            self.types[j.get("id", 0)] = j.get("type", 0)
        elif action == "result" and j.get("type") == 105:
            f = j.get("fields") or [0, 0]
            genre = self.types.get(j.get("id", 0))
            if genre == self.COPIE:
                self.copies = (f[0], f[1])
            elif genre == self.CONSTRUCTIONS:
                self.constructions = (f[0], f[1])
        elif action == "msg" and j.get("level", 9) <= 1:
            self.message = en_francais(sans_ansi(j.get("msg", "")))

    @property
    def pourcentage(self) -> float | None:
        fait = self.copies[0] + self.constructions[0]
        total = self.copies[1] + self.constructions[1]
        return None if total <= 0 else min(100.0, 100.0 * fait / total)

    @property
    def resume(self) -> str:
        d, t = self.copies
        s = f"{d} / {t} logiciels téléchargés" if t else "Préparation du téléchargement…"
        if self.constructions[1]:
            s += f" · {self.constructions[0]} / {self.constructions[1]} préparés"
        return s


# --------------------------------------------------------------------------------------
# L'installateur
# --------------------------------------------------------------------------------------
class Installateur(AppPalinGone):
    TITLE = "Installation de PalinGoneOS"
    TITRE_COTE = "Installation"
    ETAPES = ETAPES
    CONSEIL_ERREUR = ("Vous pouvez réessayer. Si le problème revient, redémarrez sur la clé USB et "
                      "recommencez l'installation.")

    def __init__(self) -> None:
        super().__init__(ASSETS)
        self.moteur = Moteur()

    def demarrer(self) -> None:
        self.deroulement()

    async def etape_auto(self, i: int, statut: str, *args: str, entree: str | None = None) -> str:
        """Lance une étape du moteur en affichant son avancement. Renvoie sa sortie."""
        while True:
            self.aller(i)
            self.progression(None, statut)
            self.travail_en_cours = True
            code, out, err = await self.moteur.lancer(*args, entree=entree)
            self.travail_en_cours = False
            if code == 0:
                self.faites.add(i)
                self.maj_etapes()
                return out
            probleme = next((sans_ansi(l).replace("Problème : ", "", 1) for l in err.splitlines()[::-1]
                             if "Problème" in l), sans_ansi(err)[-300:])
            if await self.erreur(probleme) != "reessayer":
                self.exit(10)
                raise asyncio.CancelledError

    # ---------------- Le déroulement ----------------
    @work(exclusive=True)
    async def deroulement(self) -> None:
        m = self.moteur
        code, _, err = await m.lancer("verifier")
        if code != 0:
            await self.erreur(sans_ansi(err).replace("Problème : ", ""))
            self.exit(10)
            return

        # 1. Bienvenue
        self.aller(0)
        self.progression(0, "Prêt à commencer.")
        r = await self.afficher(
            Static("Bienvenue !", classes="titre"),
            Static("Cet assistant va installer PalinGoneOS sur cet ordinateur. Il vous pose "
                   "d'abord quelques questions, puis il s'occupe de tout.", classes="texte"),
            Static("Avant de commencer, vérifiez que :\n"
                   "  • l'ordinateur est branché sur secteur ;\n"
                   "  • vous pouvez vous connecter à Internet (câble ou Wi-Fi) ;\n"
                   "  • le disque ne contient plus rien d'important : il sera entièrement effacé.",
                   classes="texte"),
            boutons=[("commencer", "Commencer", "primary"), ("quitter", "Quitter", "default")])
        if r != "commencer":
            self.exit(10)
            return

        # 2. Internet
        self.aller(1)
        while True:
            self.progression(None, "Vérification de la connexion à Internet…")
            code, _, _ = await m.lancer("internet")
            if code == 0:
                break
            self.progression(0, "Pas de connexion à Internet.")
            r = await self.afficher(
                Static("Cet ordinateur n'est pas connecté à Internet.", classes="attention"),
                Static("  • Avec un câble : branchez-le, puis cliquez sur « Réessayer ».\n"
                       "  • En Wi-Fi : cliquez sur « Se connecter au Wi-Fi », choisissez votre réseau, "
                       "tapez son mot de passe, puis quittez avec Échap.", classes="texte"),
                boutons=[("wifi", "Se connecter au Wi-Fi", "primary"), ("reessayer", "Réessayer", "default"),
                         ("quitter", "Quitter", "default")])
            if r == "quitter":
                self.exit(10)
                return
            if r == "wifi" and not SIMULATION:
                with self.suspend():
                    os.system("nmtui connect")
        self.faites.add(1)

        # 3. Disque
        self.aller(2)
        disque = await self.choisir_disque()
        if disque is None:
            self.exit(10)
            return
        self.faites.add(2)

        # 4. Compte
        self.aller(3)
        compte = await self.demander_compte()
        self.faites.add(3)

        # Dernière vérification avant d'effacer
        self.progression(0, "Tout est prêt.")
        r = await self.afficher(
            Static("Tout est prêt", classes="titre"),
            Static(f"Disque : {disque}   (entièrement effacé)\n"
                   f"Nom affiché : {compte['nom']}\n"
                   f"Identifiant : {compte['identifiant']}\n"
                   f"Nom de la machine : {compte['machine']}", classes="mono"),
            Static("La suite se fait toute seule : comptez de 30 minutes à plus d'une heure, selon "
                   "votre connexion. Laissez l'ordinateur allumé et branché.", classes="texte"),
            boutons=[("installer", "Lancer l'installation", "primary"), ("quitter", "Quitter", "default")])
        if r != "installer":
            self.exit(10)
            return

        # 5 à 7. Étapes automatiques
        await self.etape_auto(4, "Préparation du disque…", "preparer", disque)
        await self.afficher(Static("La suite se fait toute seule", classes="titre"),
                            Static("Le disque est prêt. Détection du matériel de cet ordinateur…", classes="texte"))
        out = await self.etape_auto(5, "Détection du matériel…", "materiel")
        carte = next((l.split("=", 1)[1] for l in out.splitlines() if l.startswith("CARTE=")), "")
        await self.afficher(Static("La suite se fait toute seule", classes="titre"),
                            Static(f"Carte graphique : {carte}.", classes="texte"))
        await self.etape_auto(5, "Enregistrement de votre compte…", "compte",
                              compte["nom"], compte["identifiant"], compte["machine"])
        out = await self.etape_auto(6, "Téléchargement de la dernière version de PalinGoneOS…", "telecharger")
        version = next((l.split("=", 1)[1] for l in out.splitlines() if l.startswith("VERSION=")), "")
        await self.afficher(Static("La suite se fait toute seule", classes="titre"),
                            Static(f"PalinGoneOS {version} téléchargé.", classes="texte"))

        # 8. Installation, avec la vraie progression
        await self.installer()

        # 9. Finalisation
        self.aller(8)
        await self.afficher(Static("Presque fini !", classes="titre"),
                            Static("Enregistrement de votre mot de passe et derniers rangements.", classes="texte"))
        await self.etape_auto(8, "Enregistrement du mot de passe…", "motdepasse", compte["identifiant"],
                              entree=compte["motdepasse"] + "\n")
        await self.etape_auto(8, "Finalisation…", "terminer")
        self.faites.add(8)
        self.etape = len(ETAPES)
        self.maj_etapes()
        self.query_one("#contenu").border_title = "C'est terminé !"
        self.progression(100, "PalinGoneOS est installé.")
        await self.afficher(
            Static("PalinGoneOS est installé !", classes="titre"),
            Static("Retirez la clé USB, puis cliquez sur « Redémarrer ». À l'écran de connexion, "
                   f"choisissez « {compte['nom']} » et tapez votre mot de passe.", classes="texte"),
            boutons=[("redemarrer", "Redémarrer", "primary")])
        if not SIMULATION:
            os.system("systemctl reboot")
        self.exit(0)

    async def choisir_disque(self) -> str | None:
        while True:
            self.progression(0, "Choisissez le disque.")
            _, out, _ = await self.moteur.lancer("disques")
            disques = [l.split("\t") for l in out.splitlines() if l.strip()]
            if not disques:
                await self.erreur("Aucun disque n'a été trouvé sur cet ordinateur.")
                return None
            liste = OptionList(*[
                Option(Text.assemble((f"{d[0]:<16}", "bold"), (f"{d[1]:>9}   ", "bold"), (d[3] if len(d) > 3 else "", "italic")),
                       id=str(i)) for i, d in enumerate(disques)])
            r = await self.afficher(
                Static("Sur quel disque installer PalinGoneOS ?", classes="titre"),
                Static("La clé USB n'apparaît pas dans la liste. Cliquez sur un disque, ou "
                       "choisissez-le avec les flèches puis Entrée.", classes="aide"),
                liste,
                boutons=[("valider", "Choisir ce disque", "primary"), ("quitter", "Quitter", "default")])
            if r == "quitter":
                return None
            idx = liste.highlighted if liste.highlighted is not None else 0
            chemin, taille, octets = disques[idx][0], disques[idx][1], int(disques[idx][2] or 0)
            go = octets // 1000 ** 3
            if go < 64:
                await self.afficher(
                    Static(f"Ce disque est trop petit ({go} Go). Il en faut au moins 64.", classes="attention"),
                    boutons=[("retour", "Choisir un autre disque", "primary")])
                continue
            avertissement = []
            if go < 120:
                avertissement = [Static(f"Ce disque fait {go} Go : c'est suffisant, mais 128 Go ou plus sont "
                                        "conseillés pour avoir de la place lors des mises à jour.", classes="aide")]
            _, contenu, _ = await self.moteur.lancer("contenu", chemin)
            champ = Input(placeholder="EFFACER", id="effacer")
            message = Static("", classes="erreur")
            while True:
                r = await self.afficher(
                    Static(f"{chemin}  ({taille})", classes="titre"),
                    Static(f"Tout ce qui se trouve sur {chemin} va être effacé définitivement.", classes="attention"),
                    Static("Pour confirmer, tapez EFFACER en majuscules :", classes="etiquette"),
                    champ, message,
                    *avertissement,
                    Static("Voici ce qu'il contient actuellement :", classes="texte"),
                    Static(contenu.rstrip(), classes="mono"),
                    boutons=[("valider", "Effacer et continuer", "error"), ("retour", "Choisir un autre disque", "default")])
                if r == "retour":
                    break
                if champ.value.strip() == "EFFACER":
                    return chemin
                message.update("Le mot tapé n'est pas « EFFACER » : rien n'a été effacé.")
                champ = Input(placeholder="EFFACER", id="effacer")
                message = Static("Le mot tapé n'est pas « EFFACER » : rien n'a été effacé.", classes="erreur")

    async def demander_compte(self) -> dict[str, str]:
        nom = Input(placeholder="par exemple : Dylan, Papa", id="nom")
        ident = Input(placeholder="proposé à partir du nom", id="identifiant")
        machine = Input(placeholder="proposé à partir de l'identifiant", id="machine")
        mdp = Input(password=True, placeholder="votre mot de passe", id="mdp")
        mdp2 = Input(password=True, placeholder="le même, une seconde fois", id="mdp2")
        message = Static("", classes="erreur")
        self._ident_touche = False
        self._machine_touche = False

        def champ(etiquette: str, widget: Input, aide: str) -> Vertical:
            morceaux = [Static(etiquette, classes="etiquette"), widget]
            if aide:
                morceaux.append(Static(aide, classes="aide"))
            return Vertical(*morceaux, classes="champ")

        self.progression(0, "Quelques informations sur vous.")
        while True:
            await self.afficher(
                Static("Votre compte", classes="titre"),
                Horizontal(
                    Vertical(
                        champ("Nom affiché à la connexion", nom, ""),
                        champ("Identifiant", ident, "En minuscules, sans accent ni espace (dossier /home/…)."),
                        champ("Nom de la machine", machine, "Pour la reconnaître sur le réseau."),
                        classes="colonne"),
                    Vertical(
                        champ("Mot de passe", mdp, "Il ne s'affiche pas en clair : c'est normal."),
                        champ("Mot de passe, une seconde fois", mdp2, ""),
                        classes="colonne"),
                    classes="colonnes"),
                message,
                boutons=[("valider", "Continuer", "primary")])
            v_nom = nom.value.strip() or "PalinGone"
            v_id = ident.value.strip()
            v_machine = machine.value.strip()
            if not v_id:
                v_id = (await self.moteur.lancer("proposer-identifiant", v_nom))[1].strip()
            if not v_machine:
                v_machine = ("pc-" + v_id.replace("_", "-"))[:63]
            erreurs = []
            if (await self.moteur.lancer("valider", "nom", v_nom))[0] != 0:
                erreurs.append("Le nom affiché contient un caractère non accepté.")
            if (await self.moteur.lancer("valider", "identifiant", v_id))[0] != 0:
                erreurs.append("L'identifiant n'est pas possible : minuscules, chiffres, tirets, en commençant "
                               "par une lettre (pas de nom réservé comme « root »).")
            if (await self.moteur.lancer("valider", "machine", v_machine))[0] != 0:
                erreurs.append("Le nom de la machine n'est pas possible : minuscules, chiffres et tirets "
                               "(pas de tiret au début ni à la fin).")
            if not mdp.value:
                erreurs.append("Choisissez un mot de passe.")
            elif mdp.value != mdp2.value:
                erreurs.append("Les deux mots de passe ne sont pas identiques.")
            if not erreurs:
                return {"nom": v_nom, "identifiant": v_id, "machine": v_machine, "motdepasse": mdp.value}
            # On garde ce qui a été tapé et on affiche ce qui ne va pas.
            ident.value, machine.value = v_id, v_machine
            message = Static("\n".join(erreurs), classes="erreur")
            nom, ident, machine = self._recopier(nom), self._recopier(ident), self._recopier(machine)
            mdp, mdp2 = self._recopier(mdp), self._recopier(mdp2)

    @staticmethod
    def _recopier(champ: Input) -> Input:
        nouveau = Input(value=champ.value, placeholder=champ.placeholder, password=champ.password, id=champ.id)
        return nouveau

    @on(Input.Changed, "#nom")
    async def nom_change(self, event: Input.Changed) -> None:
        # Tant que l'identifiant n'a pas été tapé à la main, on le propose à partir du nom.
        ident = self.query("#identifiant")
        if not ident or getattr(self, "_ident_touche", False):
            return
        _, out, _ = await self.moteur.lancer("proposer-identifiant", event.value.strip() or "PalinGone")
        champ = ident.first(Input)
        champ.value = out.strip()
        machine = self.query("#machine")
        if machine and not getattr(self, "_machine_touche", False):
            machine.first(Input).value = ("pc-" + out.strip().replace("_", "-"))[:63]

    @on(Input.Changed, "#identifiant")
    def ident_change(self, event: Input.Changed) -> None:
        if event.input.has_focus:
            self._ident_touche = True
            machine = self.query("#machine")
            if machine and not getattr(self, "_machine_touche", False):
                machine.first(Input).value = ("pc-" + event.value.strip().replace("_", "-"))[:63]

    @on(Input.Changed, "#machine")
    def machine_change(self, event: Input.Changed) -> None:
        if event.input.has_focus:
            self._machine_touche = True

    async def installer(self) -> None:
        while True:
            self.aller(7)
            journal = RichLog(wrap=True, markup=False, max_lines=400)
            await self.afficher(
                Static("L'installation est en cours", classes="titre"),
                Static("PalinGoneOS télécharge et installe ses logiciels. Cela peut durer de 30 minutes "
                       "à plus d'une heure : laissez l'ordinateur allumé et branché.", classes="texte"),
                journal)
            suivi = SuiviNix()
            self.progression(None, "Démarrage de l'installation…")
            self.travail_en_cours = True
            code = 1
            dernier_probleme = ""
            async for ligne in self.moteur.suivre("installer", "--log-format", "internal-json"):
                if isinstance(ligne, int):
                    code = ligne
                    break
                avant = suivi.message
                suivi.lire(ligne)
                if "Problème" in ligne:
                    dernier_probleme = sans_ansi(ligne).replace("Problème : ", "", 1)
                if suivi.message and suivi.message != avant:
                    journal.write(suivi.message)
                p = suivi.pourcentage
                self.progression(p, suivi.resume + (f"  ·  {suivi.message[:90]}" if suivi.message else ""))
            self.travail_en_cours = False
            if code == 0:
                self.faites.add(7)
                self.progression(100, "Logiciels installés.")
                return
            if await self.erreur(dernier_probleme or suivi.message) != "reessayer":
                self.exit(10)
                raise asyncio.CancelledError


def main() -> None:
    try:
        colonnes, lignes = os.get_terminal_size()
    except OSError:
        colonnes, lignes = 0, 0
    if colonnes and (colonnes < 100 or lignes < 36):
        sys.exit(3)
    code = Installateur().run()
    sys.exit(code if isinstance(code, int) else 0)


if __name__ == "__main__":
    main()
