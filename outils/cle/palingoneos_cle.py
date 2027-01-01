"""PalinGoneOS — créer la clé USB d'installation, depuis Windows, macOS ou Linux.

Télécharge la dernière clé d'installation publiée sur GitHub, vérifie qu'elle est intacte,
trouve les clés USB branchées, écrit l'image sur celle choisie, puis relit la clé pour
s'assurer que tout est bien écrit. Même présentation que l'installateur de PalinGoneOS.

Lancement :
  Windows : double-clic sur PalinGoneOS-Cle-Windows.exe (les droits administrateur sont demandés)
  macOS   : dans le Terminal, ./PalinGoneOS-Cle-macOS (le mot de passe est demandé)
  Linux   : dans un terminal, ./PalinGoneOS-Cle-Linux (le mot de passe est demandé)
  PalinGoneOS : nix run github:PalinGone-Master/PalinGoneOS#cle

Variables d'environnement (pour les essais) :
  PGOS_ISO_URL        adresse de l'image (par défaut : la version publiée sur GitHub)
  PGOS_CLE_FICHIER    écrire dans ce fichier au lieu d'une vraie clé (il apparaît comme une clé)
  PGOS_SIMULATION     1 = démonstration complète sans rien télécharger ni écrire
"""
from __future__ import annotations

import asyncio
import hashlib
import json
import os
import platform
import plistlib
import shutil
import ssl
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path

from rich.text import Text
from textual import work
from textual.widgets import OptionList, Static
from textual.widgets.option_list import Option


def _dossier_ressources() -> Path:
    """Logos et charte : à côté du programme une fois empaqueté (PyInstaller), sinon
    dans installer/ui du dépôt."""
    if getattr(sys, "frozen", False):
        return Path(getattr(sys, "_MEIPASS", Path(sys.executable).parent))
    ici = Path(__file__).resolve().parent
    for candidat in (ici, ici.parent.parent / "installer" / "ui"):
        if (candidat / "palingone_tui.py").exists():
            return candidat
    return ici


RESSOURCES = Path(os.environ.get("PGOS_ASSETS", _dossier_ressources()))
sys.path.insert(0, str(RESSOURCES))
from palingone_tui import AppPalinGone  # noqa: E402

DEPOT = "https://github.com/PalinGone-Master/PalinGoneOS"
ISO_URL = os.environ.get("PGOS_ISO_URL", f"{DEPOT}/releases/download/installateur/PalinGoneOS-installateur.iso")
CLE_FICHIER = os.environ.get("PGOS_CLE_FICHIER", "")
SIMULATION = os.environ.get("PGOS_SIMULATION") == "1"
SYSTEME = platform.system()  # "Windows", "Darwin" ou "Linux"
MORCEAU = 4 * 1024 * 1024    # on lit et écrit par morceaux de 4 Mo
MIO = 1024 * 1024

ETAPES = [
    "Bienvenue",
    "Téléchargement",
    "Choix de la clé",
    "Écriture sur la clé",
    "Vérification",
    "Terminé",
]


def taille_lisible(octets: float) -> str:
    for unite in ("o", "Ko", "Mo", "Go", "To"):
        if octets < 1000 or unite == "To":
            return f"{octets:.1f} {unite}".replace(".", ",") if unite not in ("o", "Ko") else f"{octets:.0f} {unite}"
        octets /= 1000
    return ""


def duree_lisible(secondes: float) -> str:
    secondes = int(secondes)
    if secondes < 60:
        return f"{secondes} s"
    if secondes < 3600:
        return f"{secondes // 60} min {secondes % 60:02d} s"
    return f"{secondes // 3600} h {secondes % 3600 // 60:02d} min"


def contexte_ssl() -> ssl.SSLContext:
    try:
        import certifi  # fourni dans les versions empaquetées (macOS n'a pas les certificats)
        return ssl.create_default_context(cafile=certifi.where())
    except ImportError:
        return ssl.create_default_context()


def dossier_cache() -> Path:
    """Où garder l'image téléchargée (pour ne pas la retélécharger la fois suivante)."""
    if SYSTEME == "Windows":
        base = Path(os.environ.get("LOCALAPPDATA", tempfile.gettempdir()))
    else:
        maison = Path.home()
        utilisateur = os.environ.get("SUDO_USER")
        if utilisateur:  # lancé avec sudo : on range chez la personne, pas chez root
            try:
                import pwd
                maison = Path(pwd.getpwnam(utilisateur).pw_dir)
            except (KeyError, ImportError):
                pass
        base = maison / ("Library/Caches" if SYSTEME == "Darwin" else ".cache")
    dossier = base / "PalinGoneOS"
    dossier.mkdir(parents=True, exist_ok=True)
    return dossier


@dataclass
class Cle:
    ident: str    # ce qui sert à l'écrire : /dev/sdb, /dev/disk4, 2 (numéro de disque Windows)
    nom: str      # ce qu'on montre : « SanDisk Ultra »
    taille: int   # en octets


# --------------------------------------------------------------------------------------
# Les clés USB, selon le système
# --------------------------------------------------------------------------------------
def _executer(commande: list[str], entree: str | None = None) -> str:
    drapeaux = {"creationflags": 0x08000000} if SYSTEME == "Windows" else {}  # pas de fenêtre noire
    res = subprocess.run(commande, input=entree, capture_output=True, text=True, **drapeaux)
    if res.returncode != 0:
        raise RuntimeError((res.stderr or res.stdout or "").strip() or f"échec de {commande[0]}")
    return res.stdout


def lister_cles() -> list[Cle]:
    if SIMULATION:
        return [Cle("simulation-1", "SanDisk Ultra (démonstration)", 32_010_928_128),
                Cle("simulation-2", "Kingston DataTraveler (démonstration)", 15_502_147_584)]
    if CLE_FICHIER:
        taille = max(Path(CLE_FICHIER).stat().st_size if Path(CLE_FICHIER).exists() else 0, 8_000_000_000)
        return [Cle(CLE_FICHIER, "Fichier d'essai", taille)]
    if SYSTEME == "Linux":
        donnees = json.loads(_executer(["lsblk", "-J", "-b", "-d", "-o", "PATH,SIZE,MODEL,VENDOR,TRAN,RM,HOTPLUG,TYPE"]))
        cles = []
        for d in donnees.get("blockdevices", []):
            amovible = d.get("tran") == "usb" or str(d.get("rm")).lower() in ("1", "true") \
                or str(d.get("hotplug")).lower() in ("1", "true")
            if d.get("type") == "disk" and amovible and int(d.get("size") or 0) > 0:
                nom = " ".join(x for x in ((d.get("vendor") or "").strip(), (d.get("model") or "").strip()) if x)
                cles.append(Cle(d["path"], nom or d["path"], int(d["size"])))
        return cles
    if SYSTEME == "Darwin":
        liste = plistlib.loads(_executer(["diskutil", "list", "-plist", "external", "physical"]).encode())
        cles = []
        for disque in liste.get("WholeDisks", []):
            info = plistlib.loads(_executer(["diskutil", "info", "-plist", f"/dev/{disque}"]).encode())
            if info.get("Internal", True):
                continue
            cles.append(Cle(f"/dev/{disque}", info.get("MediaName") or disque,
                            int(info.get("TotalSize") or info.get("Size") or 0)))
        return cles
    if SYSTEME == "Windows":
        sortie = _executer(["powershell", "-NoProfile", "-Command",
                            "Get-Disk | Where-Object { $_.BusType -eq 'USB' } | "
                            "Select-Object Number, FriendlyName, Size | ConvertTo-Json -Compress"]).strip()
        if not sortie:
            return []
        donnees = json.loads(sortie)
        if isinstance(donnees, dict):
            donnees = [donnees]
        return [Cle(str(d["Number"]), d.get("FriendlyName") or f"Disque {d['Number']}", int(d.get("Size") or 0))
                for d in donnees]
    return []


def preparer_cle(cle: Cle) -> None:
    """Détache la clé du système (plus rien d'ouvert dessus) avant de l'écrire."""
    if SIMULATION or CLE_FICHIER:
        return
    if SYSTEME == "Linux":
        sortie = _executer(["lsblk", "-ln", "-o", "PATH,MOUNTPOINTS", cle.ident])
        for ligne in sortie.splitlines():
            morceaux = ligne.split(None, 1)
            if len(morceaux) == 2 and morceaux[1].strip():
                subprocess.run(["umount", morceaux[0]], capture_output=True)
    elif SYSTEME == "Darwin":
        _executer(["diskutil", "unmountDisk", "force", cle.ident])
    elif SYSTEME == "Windows":
        # « clean » retire les partitions : Windows n'a plus rien d'ouvert sur la clé.
        _executer(["diskpart"], entree=f"select disk {int(cle.ident)}\nclean\nrescan\nexit\n")
        time.sleep(2)


def chemin_brut(cle: Cle) -> str:
    if CLE_FICHIER:
        return cle.ident
    if SYSTEME == "Windows":
        return rf"\\.\PhysicalDrive{int(cle.ident)}"
    if SYSTEME == "Darwin":
        return cle.ident.replace("/dev/disk", "/dev/rdisk")  # accès direct, bien plus rapide
    return cle.ident


def ejecter_cle(cle: Cle) -> None:
    if SIMULATION or CLE_FICHIER:
        return
    if SYSTEME == "Linux":
        if shutil.which("udisksctl"):
            subprocess.run(["udisksctl", "power-off", "-b", cle.ident], capture_output=True)
        elif shutil.which("eject"):
            subprocess.run(["eject", cle.ident], capture_output=True)
    elif SYSTEME == "Darwin":
        subprocess.run(["diskutil", "eject", cle.ident], capture_output=True)


# --------------------------------------------------------------------------------------
# Téléchargement, écriture, vérification (dans des fils à part : l'écran reste vivant)
# --------------------------------------------------------------------------------------
class Suivi:
    """Avancement partagé entre le travail en cours et l'écran."""

    def __init__(self, total: int = 0) -> None:
        self.fait = 0
        self.total = total
        self.debut = time.monotonic()
        self.depart = 0

    def texte(self, verbe: str) -> str:
        ecoule = max(0.001, time.monotonic() - self.debut)
        vitesse = (self.fait - self.depart) / ecoule
        s = f"{verbe} {taille_lisible(self.fait)} sur {taille_lisible(self.total)}" if self.total else verbe
        if vitesse > 0:
            s += f"  ·  {taille_lisible(vitesse)}/s"
            if self.total and self.fait < self.total and ecoule > 2:
                s += f"  ·  encore {duree_lisible((self.total - self.fait) / vitesse)}"
        return s

    @property
    def pourcentage(self) -> float | None:
        return None if not self.total else min(100.0, 100.0 * self.fait / self.total)


def telecharger(url: str, destination: Path, suivi: Suivi) -> str:
    """Télécharge (en reprenant un téléchargement interrompu) et renvoie l'empreinte SHA-256."""
    contexte = contexte_ssl()
    partiel = destination.with_suffix(destination.suffix + ".part")
    empreinte = hashlib.sha256()
    deja = partiel.stat().st_size if partiel.exists() else 0
    if deja:
        with open(partiel, "rb") as f:
            while bloc := f.read(MORCEAU):
                empreinte.update(bloc)
    requete = urllib.request.Request(url, headers={"User-Agent": "PalinGoneOS-Cle",
                                                   **({"Range": f"bytes={deja}-"} if deja else {})})
    with urllib.request.urlopen(requete, context=contexte, timeout=60) as rep:
        if deja and rep.status != 206:  # le serveur ne sait pas reprendre : on recommence
            deja = 0
            empreinte = hashlib.sha256()
        reste = int(rep.headers.get("Content-Length") or 0)
        suivi.total = deja + reste
        suivi.fait = suivi.depart = deja
        suivi.debut = time.monotonic()
        with open(partiel, "ab" if deja else "wb") as f:
            while bloc := rep.read(MORCEAU // 4):
                f.write(bloc)
                empreinte.update(bloc)
                suivi.fait += len(bloc)
    partiel.replace(destination)
    return empreinte.hexdigest()


def empreinte_attendue(url: str) -> str:
    contexte = contexte_ssl()
    requete = urllib.request.Request(url + ".sha256", headers={"User-Agent": "PalinGoneOS-Cle"})
    with urllib.request.urlopen(requete, context=contexte, timeout=30) as rep:
        return rep.read().decode().split()[0].strip().lower()


def empreinte_fichier(chemin: Path, suivi: Suivi) -> str:
    empreinte = hashlib.sha256()
    suivi.total = chemin.stat().st_size
    suivi.fait = suivi.depart = 0
    suivi.debut = time.monotonic()
    with open(chemin, "rb") as f:
        while bloc := f.read(MORCEAU):
            empreinte.update(bloc)
            suivi.fait += len(bloc)
    return empreinte.hexdigest()


def _ouvrir(chemin: str, ecriture: bool) -> int:
    drapeaux = (os.O_RDWR if ecriture else os.O_RDONLY) | getattr(os, "O_BINARY", 0)
    if CLE_FICHIER and ecriture:
        drapeaux |= os.O_CREAT
    return os.open(chemin, drapeaux, 0o644)


def ecrire(cle: Cle, iso: Path, suivi: Suivi) -> None:
    """Écrit l'image au début de la clé. Sous Windows, le premier Mo (la table des partitions)
    est écrit en dernier : Windows ne voit ainsi la clé « apparaître » qu'une fois finie."""
    taille = iso.stat().st_size
    suivi.total, suivi.fait, suivi.depart, suivi.debut = taille, 0, 0, time.monotonic()
    fd = _ouvrir(chemin_brut(cle), ecriture=True)
    try:
        debut_differe = MIO if SYSTEME == "Windows" and not CLE_FICHIER else 0
        depuis_synchro = 0
        with open(iso, "rb") as source:
            source.seek(debut_differe)
            os.lseek(fd, debut_differe, os.SEEK_SET)
            suivi.fait = debut_differe
            while bloc := source.read(MORCEAU):
                if len(bloc) % 512:  # les disques s'écrivent par secteurs entiers
                    bloc += b"\0" * (512 - len(bloc) % 512)
                os.write(fd, bloc)
                suivi.fait = min(taille, suivi.fait + len(bloc))
                depuis_synchro += len(bloc)
                if depuis_synchro >= 64 * MIO and SYSTEME == "Linux":
                    os.fsync(fd)  # sinon Linux garde tout en mémoire et la barre ment
                    depuis_synchro = 0
            if debut_differe:
                source.seek(0)
                os.lseek(fd, 0, os.SEEK_SET)
                os.write(fd, source.read(debut_differe))
        os.fsync(fd)
    finally:
        os.close(fd)
    suivi.fait = taille


def verifier(cle: Cle, iso: Path, attendue: str, suivi: Suivi) -> bool:
    """Relit sur la clé exactement la taille de l'image et compare les empreintes."""
    taille = iso.stat().st_size
    suivi.total, suivi.fait, suivi.depart, suivi.debut = taille, 0, 0, time.monotonic()
    empreinte = hashlib.sha256()
    fd = _ouvrir(chemin_brut(cle), ecriture=False)
    try:
        if SYSTEME == "Linux" and hasattr(os, "posix_fadvise"):
            os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)  # relire la clé, pas la mémoire
        reste = taille
        while reste > 0:
            a_lire = min(MORCEAU, reste)
            arrondi = (a_lire + 511) // 512 * 512  # lectures par secteurs entiers
            bloc = os.read(fd, arrondi)
            if not bloc:
                break
            bloc = bloc[:a_lire]
            empreinte.update(bloc)
            reste -= len(bloc)
            suivi.fait += len(bloc)
    finally:
        os.close(fd)
    return empreinte.hexdigest() == attendue


# --------------------------------------------------------------------------------------
# L'écran
# --------------------------------------------------------------------------------------
class OutilCle(AppPalinGone):
    TITLE = "PalinGoneOS — créer la clé d'installation"
    TITRE_COTE = "Clé d'installation"
    ETAPES = ETAPES
    CONSEIL_ERREUR = "Vous pouvez réessayer. Vérifiez la connexion à Internet et que la clé est bien branchée."

    def __init__(self) -> None:
        super().__init__(RESSOURCES)
        self.iso = dossier_cache() / "PalinGoneOS-installateur.iso"

    def demarrer(self) -> None:
        self.deroulement()

    async def suivre(self, travail, suivi: Suivi, verbe: str):
        """Lance un travail dans un fil à part et met la barre à jour pendant ce temps."""
        tache = asyncio.get_running_loop().run_in_executor(None, travail)
        while not tache.done():
            self.progression(suivi.pourcentage, suivi.texte(verbe))
            await asyncio.sleep(0.25)
        self.progression(suivi.pourcentage, suivi.texte(verbe))
        return await tache

    @work(exclusive=True)
    async def deroulement(self) -> None:
        # 1. Bienvenue
        self.aller(0)
        self.progression(0, "Prêt à commencer.")
        r = await self.afficher(
            Static("Créer la clé USB d'installation de PalinGoneOS", classes="titre"),
            Static("Cet outil télécharge l'installateur de PalinGoneOS, puis l'écrit sur une clé USB. "
                   "Avec cette clé, vous pourrez installer PalinGoneOS sur n'importe quel ordinateur.",
                   classes="texte"),
            Static("Il vous faut :\n"
                   "  • une clé USB d'au moins 4 Go, dont le contenu sera entièrement effacé ;\n"
                   "  • une connexion à Internet (environ 1,5 Go à télécharger, une seule fois).",
                   classes="texte"),
            boutons=[("commencer", "Commencer", "primary"), ("quitter", "Quitter", "default")])
        if r != "commencer":
            self.exit(10)
            return

        # 2. Téléchargement
        attendue = await self.telechargement()
        if attendue is None:
            return

        # 3. Choix de la clé
        cle = await self.choisir_cle()
        if cle is None:
            return

        # 4. Écriture
        while True:
            self.aller(3)
            await self.afficher(
                Static("Écriture en cours", classes="titre"),
                Static(f"L'installateur est en train d'être écrit sur « {cle.nom} ». "
                       "Ne retirez pas la clé avant la fin.", classes="texte"))
            self.travail_en_cours = True
            try:
                self.progression(None, "Préparation de la clé…")
                if SIMULATION:
                    await self.simuler(3, "Écrit")
                else:
                    await asyncio.get_running_loop().run_in_executor(None, preparer_cle, cle)
                    suivi = Suivi()
                    await self.suivre(lambda: ecrire(cle, self.iso, suivi), suivi, "Écrit")
                self.faites.add(3)
                # 5. Vérification
                self.aller(4)
                await self.afficher(
                    Static("Vérification de la clé", classes="titre"),
                    Static("On relit toute la clé pour s'assurer que l'installateur est intact.", classes="texte"))
                if SIMULATION:
                    await self.simuler(3, "Vérifié")
                    bon = True
                else:
                    suivi = Suivi()
                    bon = await self.suivre(lambda: verifier(cle, self.iso, attendue, suivi), suivi, "Vérifié")
            except (OSError, RuntimeError) as e:
                bon = None
                message = self.explication(e)
            finally:
                self.travail_en_cours = False
            if bon:
                break
            if bon is False:
                message = ("Ce qui a été relu sur la clé ne correspond pas à l'installateur. La clé est peut-être "
                           "abîmée : réessayez, ou essayez une autre clé.")
            r = await self.erreur(message)
            if r != "reessayer":
                self.exit(10)
                return
        self.faites.add(4)

        # 6. Terminé
        await asyncio.get_running_loop().run_in_executor(None, ejecter_cle, cle)
        self.aller(5)
        self.faites.add(5)
        self.progression(100, "La clé est prête.")
        await self.afficher(
            Static("La clé d'installation est prête !", classes="titre"),
            Static("Vous pouvez retirer la clé.", classes="texte"),
            Static("Pour installer PalinGoneOS : branchez la clé sur l'ordinateur à installer, allumez-le "
                   "et, dès le début, appuyez sur la touche du menu de démarrage (souvent F12, F9, F8 ou "
                   "Échap, selon la marque). Choisissez la clé qui commence par « UEFI », puis laissez-vous "
                   "guider.", classes="texte"),
            boutons=[("fermer", "Fermer", "primary")])
        self.exit(0)

    async def simuler(self, secondes: float, verbe: str) -> None:
        suivi = Suivi(1_400_000_000)
        for i in range(int(secondes * 10) + 1):
            suivi.fait = int(suivi.total * i / (secondes * 10))
            self.progression(suivi.pourcentage, suivi.texte(verbe))
            await asyncio.sleep(0.1)

    @staticmethod
    def explication(e: BaseException) -> str:
        if isinstance(e, PermissionError):
            return "L'accès à la clé a été refusé. Relancez l'outil en tant qu'administrateur."
        if isinstance(e, urllib.error.HTTPError):
            if e.code == 404:
                return ("L'installateur n'est pas encore disponible sur GitHub. "
                        "Il est fabriqué automatiquement après chaque publication : réessayez plus tard.")
            return f"GitHub a répondu par une erreur ({e.code}). Réessayez dans quelques minutes."
        if isinstance(e, urllib.error.URLError):
            return "Impossible de joindre GitHub : vérifiez la connexion à Internet."
        return str(e) or e.__class__.__name__

    async def telechargement(self) -> str | None:
        """Renvoie l'empreinte de l'image (téléchargée et vérifiée), ou None si l'on abandonne."""
        while True:
            self.aller(1)
            await self.afficher(
                Static("Téléchargement de l'installateur", classes="titre"),
                Static("La dernière version est téléchargée depuis GitHub, puis vérifiée. "
                       "Si le téléchargement est coupé, il reprend là où il s'était arrêté.", classes="texte"),
                Static(f"Rangé ici : {self.iso}", classes="aide"))
            self.travail_en_cours = True
            try:
                if SIMULATION:
                    await self.simuler(4, "Téléchargé")
                    self.faites.add(1)
                    return "simulation"
                self.progression(None, "Recherche de la dernière version…")
                attendue = await asyncio.get_running_loop().run_in_executor(None, empreinte_attendue, ISO_URL)
                if self.iso.exists():
                    suivi = Suivi()
                    if await self.suivre(lambda: empreinte_fichier(self.iso, suivi), suivi, "Vérifié") == attendue:
                        self.faites.add(1)
                        return attendue
                    self.iso.unlink()
                suivi = Suivi()
                obtenue = await self.suivre(lambda: telecharger(ISO_URL, self.iso, suivi), suivi, "Téléchargé")
                if obtenue == attendue:
                    self.faites.add(1)
                    return attendue
                self.iso.unlink(missing_ok=True)
                message = "Le fichier téléchargé est abîmé (son empreinte ne correspond pas). Il va être retéléchargé."
            except (OSError, urllib.error.URLError, ValueError, IndexError) as e:
                message = self.explication(e)
            finally:
                self.travail_en_cours = False
            if await self.erreur(message) != "reessayer":
                self.exit(10)
                return None

    async def choisir_cle(self) -> Cle | None:
        taille_iso = 1_400_000_000 if SIMULATION else self.iso.stat().st_size
        while True:
            self.aller(2)
            self.progression(0, "Branchez la clé USB, puis choisissez-la.")
            try:
                cles = await asyncio.get_running_loop().run_in_executor(None, lister_cles)
            except (OSError, RuntimeError, ValueError) as e:
                if await self.erreur(self.explication(e)) != "reessayer":
                    self.exit(10)
                    return None
                continue
            if not cles:
                r = await self.afficher(
                    Static("Aucune clé USB trouvée", classes="titre"),
                    Static("Branchez une clé USB d'au moins 4 Go, attendez quelques secondes, puis cliquez "
                           "sur « Actualiser ».", classes="texte"),
                    boutons=[("actualiser", "Actualiser", "primary"), ("quitter", "Quitter", "default")])
                if r == "quitter":
                    self.exit(10)
                    return None
                continue
            liste = OptionList(*[
                Option(Text.assemble((f"{c.nom[:40]:<42}", "bold"), (f"{taille_lisible(c.taille):>10}", "bold")),
                       id=str(i)) for i, c in enumerate(cles)])
            r = await self.afficher(
                Static("Sur quelle clé écrire l'installateur ?", classes="titre"),
                Static("Seuls les disques USB sont proposés. Vérifiez bien le nom et la taille : "
                       "un disque dur USB apparaîtrait aussi.", classes="aide"),
                liste,
                boutons=[("valider", "Choisir cette clé", "primary"), ("actualiser", "Actualiser", "default"),
                         ("quitter", "Quitter", "default")])
            if r == "quitter":
                self.exit(10)
                return None
            if r == "actualiser":
                continue
            cle = cles[liste.highlighted if liste.highlighted is not None else 0]
            if cle.taille < taille_iso:
                await self.afficher(
                    Static(f"Cette clé est trop petite ({taille_lisible(cle.taille)}). Il faut au moins "
                           f"{taille_lisible(taille_iso)}.", classes="attention"),
                    boutons=[("retour", "Choisir une autre clé", "primary")])
                continue
            r = await self.afficher(
                Static(f"{cle.nom}  ({taille_lisible(cle.taille)})", classes="titre"),
                Static("Tout ce qui se trouve sur cette clé va être effacé définitivement.", classes="attention"),
                Static("Vérifiez que c'est bien la bonne clé, et qu'elle ne contient plus rien d'important.",
                       classes="texte"),
                boutons=[("effacer", "Effacer la clé et écrire", "error"), ("retour", "Choisir une autre clé", "default")])
            if r == "effacer":
                self.faites.add(2)
                return cle


# --------------------------------------------------------------------------------------
# Lancement : droits administrateur, puis l'écran
# --------------------------------------------------------------------------------------
def droits_administrateur() -> None:
    """Écrire sur une clé demande les droits administrateur : on se relance avec."""
    if SIMULATION or CLE_FICHIER:
        return
    programme = [sys.executable] + ([] if getattr(sys, "frozen", False) else [os.path.abspath(sys.argv[0])])
    if SYSTEME == "Windows":
        import ctypes
        if not ctypes.windll.shell32.IsUserAnAdmin():
            arguments = subprocess.list2cmdline(programme[1:] + sys.argv[1:])
            ctypes.windll.shell32.ShellExecuteW(None, "runas", programme[0], arguments, None, 1)
            sys.exit(0)
    elif os.geteuid() != 0:
        print("Écrire sur une clé USB demande les droits administrateur : votre mot de passe va être demandé.")
        garder = [f"{v}={os.environ[v]}" for v in ("PGOS_ISO_URL", "PGOS_ASSETS", "TERM", "COLORTERM")
                  if v in os.environ]
        os.execvp("sudo", ["sudo", "env", *garder, *programme, *sys.argv[1:]])


def main() -> None:
    droits_administrateur()
    if SYSTEME == "Windows":
        os.system("mode con: cols=140 lines=45 >nul 2>&1")  # fenêtre assez grande (console classique)
    code = OutilCle().run()
    if SYSTEME == "Windows" and getattr(sys, "frozen", False) and code not in (0, 10):
        input("Appuyez sur Entrée pour fermer…")
    sys.exit(code if isinstance(code, int) else 0)


if __name__ == "__main__":
    main()
