"""PalinGoneOS — la charte des outils en mode texte (Textual).

Partagée par l'installateur (installer/ui/installateur.py) et l'outil de création de la clé
USB (outils/cle/palingoneos_cle.py) : couleurs, logo, heure en gros chiffres, liste des
étapes, barre de progression, panneaux et boutons. Chaque outil hérite d'AppPalinGone,
donne sa liste d'ÉTAPES et écrit son déroulement dans la méthode demarrer().
"""
from __future__ import annotations

import asyncio
import re
from datetime import datetime
from pathlib import Path

from rich.text import Text
from textual import on
from textual.app import App, ComposeResult
from textual.binding import Binding
from textual.containers import Container, Horizontal, Vertical, VerticalScroll
from textual.widgets import Button, Footer, Input, OptionList, Static

VIOLET = "#7A007A"
VIOLET_CLAIR = "#B24AB2"
LILAS = "#E3A9E3"
NOIR = "#0B0A0E"
BLANC = "#F7F3F8"
GRIS = "#8E8396"
VERT = "#2E8B57"
ROUGE = "#C0304A"

JOURS = ["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche"]
MOIS = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août",
        "septembre", "octobre", "novembre", "décembre"]
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")

VIOLET = "#7A007A"
VIOLET_CLAIR = "#B24AB2"
LILAS = "#E3A9E3"
NOIR = "#0B0A0E"
BLANC = "#F7F3F8"
GRIS = "#8E8396"
VERT = "#2E8B57"
ROUGE = "#C0304A"


def date_fr(d: datetime) -> str:
    jour = "1er" if d.day == 1 else str(d.day)
    return f"{JOURS[d.weekday()]} {jour} {MOIS[d.month - 1]} {d.year}"


def sans_ansi(s: str) -> str:
    return ANSI.sub("", s).strip()



# --------------------------------------------------------------------------------------
# Gros chiffres de l'horloge (police 3 x 5, dessinée en demi-blocs)
# --------------------------------------------------------------------------------------
CHIFFRES = {
    "0": ["###", "#.#", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", ".#.", "###"],
    "2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", ".##", "..#", "###"],
    "4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"],
    "6": ["###", "#..", "###", "#.#", "###"], "7": ["###", "..#", ".#.", ".#.", ".#."],
    "8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
    ":": [".", "#", ".", "#", "."],
}


def gros_chiffres(texte: str, couleur: str) -> Text:
    """« 16:12 » en chiffres de 3 lignes de haut (chaque pixel = 2 colonnes x une demi-ligne)."""
    pixels = [""] * 6  # 5 lignes de pixels + 1 vide, pour faire 3 lignes de demi-blocs
    for i, c in enumerate(texte):
        motif = CHIFFRES.get(c, ["...", "...", "...", "...", "..."])
        for y in range(5):
            pixels[y] += ("" if i == 0 else ".") + motif[y]
    pixels[5] = "." * len(pixels[0])
    t = Text()
    for y in range(0, 6, 2):
        for x in range(len(pixels[0])):
            haut, bas = pixels[y][x] == "#", pixels[y + 1][x] == "#"
            car = "█" if haut and bas else "▀" if haut else "▄" if bas else " "
            t.append(car * 2, style=couleur)
        if y < 4:
            t.append("\n")
    return t


class Barre(Static):
    """Barre de progression pleine et épaisse, aux couleurs PalinGoneOS.
    valeur None = on ne sait pas combien de temps ça prendra : un bloc fait des allers-retours."""

    def on_mount(self) -> None:
        self.valeur: float | None = 0.0
        self._pas = 0
        self.set_interval(0.12, self._animer)

    def regler(self, valeur: float | None) -> None:
        self.valeur = valeur
        self.refresh()

    def _animer(self) -> None:
        if self.valeur is None:
            self._pas += 1
            self.refresh()

    def render(self) -> Text:
        largeur = max(10, self.size.width - 7)
        t = Text()
        if self.valeur is None:
            bloc = max(6, largeur // 6)
            course = max(1, largeur - bloc)
            pos = self._pas % (2 * course)
            pos = pos if pos < course else 2 * course - pos
            t.append("━" * pos, style=LILAS)
            t.append("█" * bloc, style=VIOLET)
            t.append("━" * (largeur - pos - bloc), style=LILAS)
            t.append("   …", style=GRIS)
        else:
            plein = round(largeur * self.valeur / 100)
            t.append("█" * plein, style=VIOLET if self.valeur < 100 else VERT)
            t.append("░" * (largeur - plein), style=LILAS)
            t.append(f" {self.valeur:4.0f} %", style=f"bold {VIOLET}")
        return t


class AppPalinGone(App):
    """La mise en page commune : logo et heure + étapes en haut, contenu, progression."""
    TITLE = "PalinGoneOS"
    TITRE_COTE = "PalinGoneOS"
    ETAPES: list[str] = []
    CONSEIL_ERREUR = "Vous pouvez réessayer."
    ENABLE_COMMAND_PALETTE = False
    CSS = f"""
    Screen {{ background: #5C005C; color: {NOIR}; }}
    .panneau {{
        background: {BLANC}; color: {NOIR};
        border: round {VIOLET}; border-title-color: {VIOLET}; border-title-style: bold;
        padding: 0 2; margin: 1 2 0 2;
    }}
    #haut {{ height: 18; }}
    #logo {{ width: 1fr; height: 17; content-align: center middle; padding: 0 1; }}
    #cote {{ width: 44; height: 17; padding: 0 2; margin: 1 2 0 0; }}
    #heure {{ height: 3; margin-top: 1; }}
    #date {{ color: {NOIR}; text-style: bold; }}
    #etapes {{ margin-top: 1; }}
    #contenu {{ height: 1fr; padding: 1 2; }}
    #corps {{ height: 1fr; }}
    #progression {{ height: 5; margin-bottom: 1; }}
    #barre {{ height: 1; margin-top: 1; }}
    #statut {{ color: {GRIS}; }}
    .titre {{ text-style: bold; color: {VIOLET}; margin-bottom: 1; }}
    .texte {{ margin-bottom: 1; }}
    .attention {{ color: {ROUGE}; text-style: bold; margin-bottom: 1; }}
    .erreur {{ color: {ROUGE}; text-style: bold; margin-bottom: 1; }}
    .aide {{ color: {GRIS}; }}
    .mono {{ background: #EDE6EF; padding: 0 1; margin-bottom: 1; width: auto; }}
    .boutons {{ height: 3; margin-top: 1; }}
    #boutons {{ dock: bottom; height: auto; max-height: 4; margin-top: 0; }}
    .boutons Button {{ margin-right: 2; }}
    Button {{ background: #EDE6EF; color: {NOIR}; border: tall #CFC6D3; min-width: 14; }}
    Button:hover {{ background: {LILAS}; }}
    Button:focus {{ text-style: bold; border: tall {VIOLET}; }}
    Button.-primary {{ background: {VIOLET}; color: {BLANC}; border: tall {VIOLET_CLAIR}; }}
    Button.-primary:hover, Button.-primary:focus {{ background: {VIOLET_CLAIR}; color: {BLANC}; border: tall {LILAS}; }}
    Button.-error {{ background: {ROUGE}; color: {BLANC}; border: tall #E06070; }}
    Button.-error:hover, Button.-error:focus {{ background: #D84A62; color: {BLANC}; border: tall {LILAS}; }}
    Input {{ background: #FFFFFF; color: {NOIR}; border: none; height: 1; width: 44; padding: 0 1; }}
    Input:focus {{ background: #F6E8F6; border: none; }}
    Input > .input--placeholder {{ color: #A99EAF; }}
    Input > .input--cursor {{ background: {VIOLET}; color: {BLANC}; }}
    .colonnes {{ height: auto; }}
    .colonne {{ width: 1fr; height: auto; }}
    .champ {{ height: auto; margin-bottom: 1; }}
    .etiquette {{ text-style: bold; }}
    OptionList {{ background: #FFFFFF; color: {NOIR}; border: none; height: auto; max-height: 8; width: 90; padding: 0 1; margin-bottom: 1; }}
    OptionList > .option-list--option-highlighted {{ background: {VIOLET}; color: {BLANC}; text-style: bold; }}
    OptionList:focus > .option-list--option-highlighted {{ background: {VIOLET}; color: {BLANC}; }}
    RichLog {{ background: #EDE6EF; color: #4A4250; height: 1fr; min-height: 4; border: none; padding: 0 1; }}
    RichLog, VerticalScroll, OptionList {{ scrollbar-color: {VIOLET_CLAIR}; scrollbar-color-hover: {VIOLET};
        scrollbar-color-active: {VIOLET}; scrollbar-background: #EDE6EF; scrollbar-background-hover: #EDE6EF;
        scrollbar-background-active: #EDE6EF; scrollbar-size-vertical: 1; }}
    /* Petits écrans (moins de 46 lignes) : en-tête plus bas, pour laisser la place au contenu. */
    Screen.compact #haut {{ height: 15; }}
    Screen.compact #logo, Screen.compact #cote {{ height: 14; }}
    Screen.compact #heure {{ margin-top: 0; }}
    Screen.compact #date {{ display: none; }}
    Screen.compact #etapes {{ margin-top: 0; }}
    Screen.compact #progression {{ margin-bottom: 0; }}
    /* Très petits écrans (moins de 36 lignes) : plus d'en-tête du tout, l'étape reste
       écrite dans le titre du cadre. */
    Screen.mini #haut {{ display: none; }}
    Screen.mini #progression {{ margin-bottom: 0; }}
    Footer {{ background: {NOIR}; color: {LILAS}; }}
    Footer > .footer--key {{ background: {VIOLET}; color: {BLANC}; }}
    """
    BINDINGS = [
        Binding("ctrl+q", "quitter", "Quitter", show=True, priority=True),
    ]

    def __init__(self, assets: Path | str | None = None) -> None:
        super().__init__()
        self.assets = Path(assets) if assets else Path(__file__).parent
        self.etape = 0
        self.faites: set[int] = set()
        self.travail_en_cours = False
        self._attente: asyncio.Future | None = None
        self.entete_large = self._lire("entete.ansi")
        self.logo_petit = self._lire("logo.ansi")

    def _lire(self, nom: str) -> str:
        f = self.assets / nom
        return f.read_text(encoding="utf-8") if f.exists() else ""

    def demarrer(self) -> None:
        """Le déroulement de l'outil (à écrire dans chaque outil, en @work)."""

    # ---------------- Mise en page ----------------
    def compose(self) -> ComposeResult:
        with Horizontal(id="haut"):
            logo = Static(id="logo", classes="panneau")
            logo.border_title = "PalinGoneOS"
            yield logo
            with Vertical(id="cote", classes="panneau") as cote:
                cote.border_title = self.TITRE_COTE
                yield Static(id="heure")
                yield Static(id="date")
                yield Static(id="etapes")
        with Container(id="contenu", classes="panneau"):
            yield VerticalScroll(id="corps")
            # Les boutons restent toujours visibles en bas, même sur un petit écran.
            yield Horizontal(id="boutons", classes="boutons")
        with Vertical(id="progression", classes="panneau") as prog:
            prog.border_title = "Progression"
            yield Barre(id="barre")
            yield Static("", id="statut")
        yield Footer()

    def on_mount(self) -> None:
        self._adapter()
        self.maj_heure()
        self.set_interval(1, self.maj_heure)
        self.maj_logo()
        self.maj_etapes()
        self.demarrer()

    def on_resize(self) -> None:
        self._adapter()
        self.maj_logo()

    def _adapter(self) -> None:
        self.screen.set_class(self.size.height < 46, "compact")
        self.screen.set_class(self.size.height < 36, "mini")

    def maj_logo(self) -> None:
        logo = self.query_one("#logo", Static)
        place = logo.content_size.width or (self.size.width - 58)
        largeur_entete = max((len(sans_ansi(l)) for l in self.entete_large.splitlines()), default=999)
        if self.entete_large and place >= largeur_entete:
            t = Text.from_ansi(self.entete_large.rstrip("\n"))
        else:
            # Écran plus étroit : le petit logo, et le nom en texte.
            t = Text.from_ansi(self.logo_petit.rstrip("\n"))
            if logo.content_size.height > 12 or not logo.content_size.height:
                t.append("\n")
                t.append("PalinGone", style=f"bold {NOIR}")
                t.append("OS", style=f"bold {VIOLET}")
        t.no_wrap = True
        t.overflow = "crop"
        logo.update(t)

    def maj_heure(self) -> None:
        maintenant = datetime.now()
        self.query_one("#heure", Static).update(gros_chiffres(maintenant.strftime("%H:%M"), VIOLET))
        self.query_one("#date", Static).update(date_fr(maintenant))

    def maj_etapes(self) -> None:
        t = Text()
        for i, nom in enumerate(self.ETAPES):
            if i in self.faites:
                t.append("  ✓ ", style=f"bold {VERT}")
                t.append(nom + "\n", style=GRIS)
            elif i == self.etape:
                t.append("  ▶ ", style=f"bold {VIOLET}")
                t.append(nom + "\n", style=f"bold {VIOLET}")
            else:
                t.append("  ○ ", style="#CFC6D3")
                t.append(nom + "\n", style=NOIR)
        self.query_one("#etapes", Static).update(t)

    def aller(self, i: int) -> None:
        for j in range(i):
            self.faites.add(j)
        self.etape = i
        contenu = self.query_one("#contenu")
        contenu.border_title = f"Étape {i + 1} sur {len(self.ETAPES)} · {self.ETAPES[i]}"
        self.maj_etapes()

    def progression(self, valeur: float | None, statut: str = "") -> None:
        self.query_one("#barre", Barre).regler(valeur)
        self.query_one("#statut", Static).update(statut)

    # ---------------- Questions ----------------
    async def afficher(self, *widgets, boutons: list[tuple[str, str, str]] | None = None) -> str | None:
        """Remplace le contenu par ces widgets (et des boutons), puis attend un bouton
        (ou Entrée dans un champ : réponse « valider »)."""
        corps = self.query_one("#corps", VerticalScroll)
        rangee = self.query_one("#boutons", Horizontal)
        await corps.remove_children()
        await rangee.remove_children()
        await corps.mount_all(list(widgets))
        if boutons:
            await rangee.mount_all([Button(texte, id=ident, variant=variante) for ident, texte, variante in boutons])
        rangee.display = bool(boutons)
        corps.scroll_home(animate=False)
        # Le premier champ ou la liste prend la main ; sinon le premier bouton.
        for w in list(corps.query("Input, OptionList")) + list(rangee.query("Button")):
            w.focus()
            break
        if not boutons:
            return None
        self._attente = asyncio.get_running_loop().create_future()
        return await self._attente

    def _repondre(self, reponse: str) -> None:
        if self._attente is not None and not self._attente.done():
            self._attente.set_result(reponse)

    @on(Button.Pressed)
    def bouton(self, event: Button.Pressed) -> None:
        self._repondre(event.button.id or "")

    @on(Input.Submitted)
    def entree(self, event: Input.Submitted) -> None:
        # Entrée dans un champ : on passe au champ suivant, ou on valide s'il n'y en a plus.
        champs = list(self.query("#corps Input"))
        if event.input in champs and champs.index(event.input) < len(champs) - 1:
            champs[champs.index(event.input) + 1].focus()
        else:
            self._repondre("valider")

    @on(OptionList.OptionSelected)
    def option_choisie(self, event: OptionList.OptionSelected) -> None:
        self._repondre("valider")

    def action_quitter(self) -> None:
        if self.travail_en_cours:
            self.notify("Un travail est en cours : laissez-le se terminer.", severity="warning")
        else:
            self.exit(10)

    async def erreur(self, message: str) -> str | None:
        self.progression(0, "")
        return await self.afficher(
            Static("Un problème est survenu", classes="titre"),
            Static(message or "L'étape s'est arrêtée à cause d'une erreur.", classes="attention"),
            Static(self.CONSEIL_ERREUR, classes="texte"),
            boutons=[("reessayer", "Réessayer", "primary"), ("quitter", "Quitter", "default")])
