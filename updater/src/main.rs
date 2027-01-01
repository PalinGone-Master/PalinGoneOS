//! PalinGoneOS — Centre de maintenance (mises à jour du système).
//!
//! Fonctionnement :
//!   1. Vérification : `git ls-remote --tags` sur le dépôt de /etc/nixos (aucune écriture,
//!      aucun droit root), comparée à /etc/palingoneos/version.
//!   2. Nouveautés : NOUVEAUTES.md de la version proposée, lu sur GitHub (ou, pour la
//!      version installée, dans /etc/nixos).
//!   3. Mise à jour : démarre l'unité systemd `palingoneos-update@VERSION.service`
//!      (autorisée par polkit pour le groupe wheel, voir palingoneos-update.nix).
//!      C'est cette unité, et non l'interface, qui tourne en root.
//!   4. Avancement : son journal est suivi en direct (`journalctl -f`) ; le service y écrit
//!      des lignes « @progres » et « @element » qui donnent la vraie barre de progression.
//!
//! Démonstration sans rien toucher : PGOS_SIMULATION=1 (ou a_jour, echec, erreur).

mod dessins;
mod logo;
mod nouveautes;
mod suivi;
mod version;

use dessins::*;
use iced::font::Weight;
use iced::futures::channel::{mpsc, oneshot};
use iced::futures::{SinkExt, StreamExt};
use iced::widget::{
    button, canvas, column, container, horizontal_space, rich_text, row, scrollable, span, stack, text,
    vertical_space, Space,
};
use iced::{
    border, gradient, Alignment, Background, Border, Color, Element, Font, Length, Radians, Shadow,
    Size, Subscription, Task, Theme, Vector,
};
use nouveautes::{Bloc, Section};
use std::io::{BufRead, BufReader};
use std::process::{Command as Proc, Stdio};
use std::time::{Duration, Instant};
use suivi::Suivi;
use version::Version;

const FICHIER_VERSION: &str = "/etc/palingoneos/version";
const DEPOT: &str = "/etc/nixos";
const MAX_LIGNES_JOURNAL: usize = 5000;

const ICONE: &[u8] = include_bytes!("../branding/icon-128x128.rgba");
const TAILLE_ICONE: u32 = 128;

const EXEMPLE_NOUVEAUTES: &str = "## 31.02 — 15 janvier 2027\n\nVos logiciels passent à leurs dernières versions, avec tous les correctifs de sécurité.\n\n- Firefox 146.0 → 147.0\n- Google Chrome 158.0 → 159.0\n- **Bureau COSMIC** 1.11 → 1.12\n- Noyau Linux 6.18.65 → 6.18.71\n\nRien à faire de votre côté : lancez la mise à jour, et laissez l'ordinateur branché.\n\n## 31.01 — 1er janvier 2027\n\nBonne année ! Pour bien la commencer, PalinGoneOS passe en version **31.01**.\n\n- **Un tout nouveau Centre de maintenance**, avec les nouveautés et une vraie barre de progression.\n- **Le pavé numérique est activé** dès l'écran de connexion.\n";

fn simulation() -> Option<String> {
    std::env::var("PGOS_SIMULATION").ok().filter(|s| !s.is_empty() && s != "0")
}

fn main() -> iced::Result {
    if std::env::var("WGPU_BACKEND").is_err() {
        std::env::set_var("WGPU_BACKEND", "vulkan,gl");
    }
    iced::application("PalinGoneOS — Centre de maintenance", Centre::update, Centre::view)
        .subscription(Centre::subscription)
        .theme(|_| theme())
        .window(iced::window::Settings {
            size: Size::new(880.0, 660.0),
            min_size: Some(Size::new(760.0, 580.0)),
            icon: iced::window::icon::from_rgba(ICONE.to_vec(), TAILLE_ICONE, TAILLE_ICONE).ok(),
            ..Default::default()
        })
        .font(include_bytes!("../branding/polices/Poppins-Regular.ttf").as_slice())
        .font(include_bytes!("../branding/polices/Poppins-Medium.ttf").as_slice())
        .font(include_bytes!("../branding/polices/Poppins-Bold.ttf").as_slice())
        .font(include_bytes!("../branding/polices/Poppins-Light.ttf").as_slice())
        .default_font(POPPINS)
        // Pas d'anticrénelage MSAA : sur les machines sans vraie carte graphique (rendu logiciel),
        // il fait disparaître les dessins. PGOS_AA=1 pour le réactiver.
        .antialiasing(std::env::var("PGOS_AA").is_ok())
        .run_with(Centre::new)
}

fn theme() -> Theme {
    Theme::custom(
        "PalinGoneOS".to_string(),
        iced::theme::Palette { background: NOIR, text: BLANC, primary: VIOLET, success: VERT, danger: ROUGE },
    )
}

// ---------------------------------------------------------------------------------------
// Vérification et nouveautés (bloquant : exécuté hors de l'interface)
// ---------------------------------------------------------------------------------------

#[derive(Debug, Clone)]
enum Resultat {
    AJour { actuelle: Version },
    Disponible { actuelle: Version, cible: Version },
}

fn git() -> Proc {
    let mut c = Proc::new("git");
    c.args(["-c", &format!("safe.directory={DEPOT}"), "-c", "http.lowSpeedLimit=1000", "-c", "http.lowSpeedTime=15", "-C", DEPOT])
        .env("GIT_TERMINAL_PROMPT", "0")
        .stdin(Stdio::null());
    c
}

fn version_installee() -> Result<Version, String> {
    if let Some(s) = simulation() {
        return Ok(Version::parse(if s == "a_jour" { "31.02" } else { "31.01" }).unwrap());
    }
    let brut = std::fs::read_to_string(FICHIER_VERSION).map_err(|e| format!("Impossible de lire {FICHIER_VERSION} : {e}"))?;
    Version::parse(&brut).ok_or_else(|| format!("Version installée illisible : « {} »", brut.trim()))
}

fn verifier() -> Result<Resultat, String> {
    if let Some(s) = simulation() {
        std::thread::sleep(Duration::from_millis(2200));
        let actuelle = version_installee()?;
        return match s.as_str() {
            "erreur" => Err("fatal: unable to access 'https://github.com/PalinGone-Master/PalinGoneOS/': Could not resolve host: github.com".into()),
            "a_jour" => Ok(Resultat::AJour { actuelle }),
            _ => Ok(Resultat::Disponible { actuelle, cible: Version::parse("31.02").unwrap() }),
        };
    }
    let actuelle = version_installee()?;
    let sortie = git()
        .args(["ls-remote", "--tags", "--refs", "origin", "v*"])
        .output()
        .map_err(|e| format!("Impossible de lancer git : {e}"))?;
    if !sortie.status.success() {
        return Err(String::from_utf8_lossy(&sortie.stderr).trim().to_string());
    }
    let cible = String::from_utf8_lossy(&sortie.stdout)
        .lines()
        .filter_map(|l| l.split('\t').nth(1))
        .filter_map(|r| r.strip_prefix("refs/tags/"))
        .filter_map(Version::parse)
        .max();
    Ok(match cible {
        Some(cible) if cible > actuelle => Resultat::Disponible { actuelle, cible },
        _ => Resultat::AJour { actuelle },
    })
}

/// « https://github.com/Proprio/Depot(.git) » ou « git@github.com:Proprio/Depot » → « Proprio/Depot ».
fn depot_github(url: &str) -> Option<String> {
    let reste = url.trim().split_once("github.com")?.1;
    let reste = reste.trim_start_matches([':', '/']).trim_end_matches('/');
    let reste = reste.strip_suffix(".git").unwrap_or(reste);
    (reste.split('/').count() == 2).then(|| reste.to_string())
}

/// NOUVEAUTES.md de la version `v` : sur GitHub pour une version à venir, sur le disque sinon.
fn lire_nouveautes(v: Version, distante: bool) -> Result<Vec<Section>, String> {
    if simulation().is_some() {
        std::thread::sleep(Duration::from_millis(500));
        let texte = std::env::var("PGOS_NOUVEAUTES")
            .ok()
            .and_then(|f| std::fs::read_to_string(f).ok())
            .unwrap_or_else(|| EXEMPLE_NOUVEAUTES.to_string());
        return Ok(nouveautes::lire(&texte));
    }
    let texte = if distante {
        let url = git().args(["remote", "get-url", "origin"]).output().map_err(|e| e.to_string())?;
        let depot = depot_github(&String::from_utf8_lossy(&url.stdout)).ok_or("dépôt hors de GitHub")?;
        let adresse = format!("https://raw.githubusercontent.com/{depot}/v{v}/NOUVEAUTES.md");
        let sortie = Proc::new("curl")
            .args(["-fsSL", "--max-time", "20", &adresse])
            .stdin(Stdio::null())
            .output()
            .map_err(|e| format!("curl : {e}"))?;
        if !sortie.status.success() {
            return Err(String::from_utf8_lossy(&sortie.stderr).trim().to_string());
        }
        String::from_utf8_lossy(&sortie.stdout).into_owned()
    } else {
        std::fs::read_to_string(format!("{DEPOT}/NOUVEAUTES.md")).map_err(|e| e.to_string())?
    };
    Ok(nouveautes::lire(&texte))
}

fn redemarrage_necessaire() -> bool {
    if simulation().is_some() {
        return true;
    }
    ["kernel", "initrd", "kernel-modules"].iter().any(|nom| {
        let demarre = std::fs::canonicalize(format!("/run/booted-system/{nom}"));
        let actuel = std::fs::canonicalize(format!("/run/current-system/{nom}"));
        matches!((demarre, actuel), (Ok(a), Ok(b)) if a != b)
    })
}

async fn en_arriere_plan<T: Send + 'static>(f: impl FnOnce() -> T + Send + 'static) -> T {
    let (tx, rx) = oneshot::channel();
    std::thread::spawn(move || {
        let _ = tx.send(f());
    });
    rx.await.expect("le travail en arrière-plan s'est arrêté brutalement")
}

// ---------------------------------------------------------------------------------------
// Mise à jour : l'unité systemd et son journal
// ---------------------------------------------------------------------------------------

fn lire_lignes<R: std::io::Read + Send + 'static>(r: R, tx: mpsc::UnboundedSender<Message>) -> std::thread::JoinHandle<()> {
    std::thread::spawn(move || {
        for ligne in BufReader::new(r).lines().map_while(Result::ok) {
            let _ = tx.unbounded_send(Message::Ligne(ligne));
        }
    })
}

fn simuler_maj(cible: Version, echec: bool, tx: mpsc::UnboundedSender<Message>) {
    let dire = |s: String, ms: u64| {
        let _ = tx.unbounded_send(Message::Ligne(s));
        std::thread::sleep(Duration::from_millis(ms));
    };
    let logiciels = ["firefox-147.0", "google-chrome-159.0", "thunderbird-147.0", "libreoffice-25.8.4", "vlc-3.0.21", "steam-1.0.0.86", "cosmic-comp-1.12.0", "mesa-26.3.3", "linux-6.18.71", "discord-1.0.173"];
    dire(format!("==> Téléchargement de la version {cible}"), 1500);
    dire("==> Construction et activation du système (patience…)".into(), 300);
    dire("building the system configuration...".into(), 2200);
    let total = 48;
    for i in 0..=total {
        let nom = logiciels[i % logiciels.len()];
        dire(format!("@element copying path '/nix/store/0123456789abcdfghijklmnpqrsvwxyz-{nom}' from 'https://cache.nixos.org'"), 0);
        dire(format!("@progres {i} {total} 0 4"), 160);
        if echec && i == 30 {
            dire("error: unable to download 'https://cache.nixos.org/nar/1x2y.nar.xz': Couldn't resolve host name (6)".into(), 300);
            dire("==> ÉCHEC : retour à la version précédente".into(), 200);
            let _ = tx.unbounded_send(Message::MajFinie(false));
            return;
        }
    }
    for i in 1..=4 {
        dire(format!("@element building '/nix/store/0123456789abcdfghijklmnpqrsvwxyz-etape-{i}.drv'"), 0);
        dire(format!("@progres {total} {total} {i} 4"), 700);
    }
    dire("activating the configuration...".into(), 1200);
    dire("setting up /etc...".into(), 1500);
    dire("reloading user units for dylan...".into(), 1500);
    dire("==> Mise à jour terminée".into(), 300);
    let _ = tx.unbounded_send(Message::MajFinie(true));
}

fn lancer_maj(cible: Version, tx: mpsc::UnboundedSender<Message>) {
    if let Some(s) = simulation() {
        return simuler_maj(cible, s == "echec", tx);
    }
    let unite = format!("palingoneos-update@{cible}.service");
    let dire = |s: String| {
        let _ = tx.unbounded_send(Message::Ligne(s));
    };
    dire(format!("Démarrage de la mise à jour vers la version {cible}…"));

    // On suit le journal AVANT de lancer l'unité, pour ne rien perdre (-n 0 : pas d'historique).
    let mut journal = Proc::new("journalctl")
        .args(["-u", &unite, "-n", "0", "-f", "-o", "cat", "--no-pager"])
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok();
    let lecteur = journal.as_mut().and_then(|j| j.stdout.take()).map(|out| lire_lignes(out, tx.clone()));

    // Pour une unité « oneshot », « start » ne rend la main qu'à la fin (succès ou échec).
    let resultat = Proc::new("systemctl").args(["start", &unite]).output();

    std::thread::sleep(Duration::from_millis(800));
    if let Some(j) = journal.as_mut() {
        let _ = j.kill();
        let _ = j.wait();
    }
    if let Some(l) = lecteur {
        let _ = l.join();
    }
    let reussi = match resultat {
        Ok(out) => {
            for l in String::from_utf8_lossy(&out.stderr).lines().filter(|l| !l.trim().is_empty()) {
                dire(l.to_string());
            }
            out.status.success()
        }
        Err(e) => {
            dire(format!("Impossible de lancer systemctl : {e}"));
            false
        }
    };
    let _ = tx.unbounded_send(Message::MajFinie(reussi));
}

fn abonnement_maj(cible: Version) -> Subscription<Message> {
    Subscription::run_with_id(
        ("mise-a-jour", cible),
        iced::stream::channel(100, move |mut sortie: mpsc::Sender<Message>| async move {
            let (tx, mut rx) = mpsc::unbounded::<Message>();
            std::thread::spawn(move || lancer_maj(cible, tx));
            while let Some(m) = rx.next().await {
                let fin = matches!(m, Message::MajFinie(_));
                let _ = sortie.send(m).await;
                if fin {
                    break;
                }
            }
            // Un abonnement ne se termine pas : il est retiré quand l'écran change.
            std::future::pending::<()>().await;
        }),
    )
}

// ---------------------------------------------------------------------------------------
// L'application
// ---------------------------------------------------------------------------------------

#[derive(Debug, Clone)]
enum Message {
    Verifier,
    Verifie(Result<Resultat, String>),
    Nouveautes(Result<Vec<Section>, String>),
    Lancer(Version),
    Ligne(String),
    MajFinie(bool),
    Animation(Instant),
    Details,
    Redemarrer,
    Fermer,
}

enum Ecran {
    Recherche,
    AJour { actuelle: Version },
    Disponible { actuelle: Version, cible: Version },
    EnCours { cible: Version },
    Fini { cible: Version, reussi: bool, redemarrage: bool },
    EchecVerification { erreur: String },
}

enum Notes {
    Chargement,
    Pretes(Vec<Section>),
    Indisponibles,
}

struct Centre {
    ecran: Ecran,
    debut: Instant,
    maintenant: Instant,
    changement: Instant,
    notes: Notes,
    suivi: Suivi,
    affiche: f32,
    journal: Vec<String>,
    details: bool,
    installee: Option<Version>,
}

fn id_journal() -> scrollable::Id {
    scrollable::Id::new("journal")
}

impl Centre {
    fn new() -> (Self, Task<Message>) {
        let maintenant = Instant::now();
        (
            Self {
                ecran: Ecran::Recherche,
                debut: maintenant,
                maintenant,
                changement: maintenant,
                notes: Notes::Chargement,
                suivi: Suivi::default(),
                affiche: 0.0,
                journal: Vec::new(),
                details: false,
                installee: version_installee().ok(),
            },
            Task::perform(en_arriere_plan(verifier), Message::Verifie),
        )
    }

    fn aller(&mut self, ecran: Ecran) {
        self.ecran = ecran;
        self.changement = Instant::now();
        self.maintenant = self.changement;
    }

    fn depuis_changement(&self) -> f32 {
        self.maintenant.saturating_duration_since(self.changement).as_secs_f32()
    }

    fn t(&self) -> f32 {
        self.maintenant.saturating_duration_since(self.debut).as_secs_f32()
    }

    fn update(&mut self, message: Message) -> Task<Message> {
        match message {
            Message::Verifier => {
                self.details = false;
                self.notes = Notes::Chargement;
                self.aller(Ecran::Recherche);
                Task::perform(en_arriere_plan(verifier), Message::Verifie)
            }
            Message::Verifie(resultat) => {
                if !matches!(self.ecran, Ecran::Recherche) {
                    return Task::none();
                }
                match resultat {
                    Ok(Resultat::AJour { actuelle }) => {
                        self.installee = Some(actuelle);
                        self.aller(Ecran::AJour { actuelle });
                        Task::perform(en_arriere_plan(move || lire_nouveautes(actuelle, false)), Message::Nouveautes)
                    }
                    Ok(Resultat::Disponible { actuelle, cible }) => {
                        self.installee = Some(actuelle);
                        self.aller(Ecran::Disponible { actuelle, cible });
                        Task::perform(en_arriere_plan(move || lire_nouveautes(cible, true)), Message::Nouveautes)
                    }
                    Err(erreur) => {
                        self.aller(Ecran::EchecVerification { erreur });
                        Task::none()
                    }
                }
            }
            Message::Nouveautes(r) => {
                self.notes = match r {
                    Ok(s) => Notes::Pretes(s),
                    Err(_) => Notes::Indisponibles,
                };
                Task::none()
            }
            Message::Lancer(cible) => {
                self.suivi = Suivi::default();
                self.affiche = 0.0;
                self.journal.clear();
                self.details = false;
                self.aller(Ecran::EnCours { cible });
                Task::none() // l'abonnement démarre tout seul (voir `subscription`)
            }
            Message::Ligne(ligne) => {
                if let Ecran::EnCours { .. } = self.ecran {
                    self.suivi.lire(&ligne);
                    if let Some(l) = suivi::traduire(&ligne) {
                        self.journal.push(l);
                        if self.journal.len() > MAX_LIGNES_JOURNAL {
                            self.journal.drain(..self.journal.len() - MAX_LIGNES_JOURNAL);
                        }
                        if self.details {
                            return scrollable::snap_to(id_journal(), scrollable::RelativeOffset::END);
                        }
                    }
                }
                Task::none()
            }
            Message::MajFinie(reussi) => {
                let cible = match self.ecran {
                    Ecran::EnCours { cible } => cible,
                    _ => return Task::none(),
                };
                if reussi {
                    self.affiche = 100.0;
                    self.installee = Some(cible);
                }
                self.details = !reussi;
                self.aller(Ecran::Fini { cible, reussi, redemarrage: reussi && redemarrage_necessaire() });
                scrollable::snap_to(id_journal(), scrollable::RelativeOffset::END)
            }
            Message::Animation(instant) => {
                self.maintenant = instant;
                if let Ecran::EnCours { .. } = self.ecran {
                    if let Some(cible) = self.suivi.cible() {
                        // La barre rejoint doucement la valeur réelle, sans jamais reculer.
                        self.affiche += ((cible - self.affiche) * 0.08).max(0.0);
                    }
                }
                Task::none()
            }
            Message::Details => {
                self.details = !self.details;
                scrollable::snap_to(id_journal(), scrollable::RelativeOffset::END)
            }
            Message::Redemarrer => {
                if simulation().is_none() {
                    let _ = Proc::new("systemctl").arg("reboot").spawn();
                }
                Task::none()
            }
            Message::Fermer => iced::exit(),
        }
    }

    fn anime(&self) -> bool {
        let recent = self.depuis_changement() < 1.2;
        match self.ecran {
            Ecran::Recherche | Ecran::EnCours { .. } => true,
            Ecran::Fini { reussi: true, .. } => self.depuis_changement() < DUREE_CONFETTIS + 0.2,
            _ => recent,
        }
    }

    fn subscription(&self) -> Subscription<Message> {
        let mut abonnements = Vec::new();
        if self.anime() {
            abonnements.push(iced::time::every(Duration::from_millis(33)).map(Message::Animation));
        }
        if let Ecran::EnCours { cible } = self.ecran {
            abonnements.push(abonnement_maj(cible));
        }
        Subscription::batch(abonnements)
    }

    // -----------------------------------------------------------------------------------
    // Affichage
    // -----------------------------------------------------------------------------------

    fn view(&self) -> Element<'_, Message> {
        let t = self.t();
        let occupe = matches!(self.ecran, Ecran::Recherche | Ecran::EnCours { .. });

        let marque = rich_text([
            span("PalinGone").font(poppins(Weight::Bold)).color(BLANC),
            span("OS").font(poppins(Weight::Bold)).color(VIOLET_CLAIR),
        ])
        .size(28);
        let mut entete = row![
            canvas(Logo { t, respire: occupe, ondes: false }).width(58).height(58),
            column![marque, text("Centre de maintenance").font(poppins(Weight::Light)).size(14).color(LILAS)].spacing(0),
            horizontal_space(),
        ]
        .spacing(14)
        .align_y(Alignment::Center);
        if let Some(v) = self.installee {
            entete = entete.push(pastille(format!("Version {v}"), false));
        }

        let voile = 1.0 - adoucir(self.depuis_changement() / 0.4);
        let mut carte = stack![container(self.ecran_actuel(t)).padding(28).width(Length::Fill).height(Length::Fill)];
        if voile > 0.0 {
            carte = carte.push(canvas(Voile { opacite: voile, couleur: CARTE }).width(Length::Fill).height(Length::Fill));
        }
        let carte = container(carte).width(Length::Fill).height(Length::Fill).style(|_: &Theme| container::Style {
            background: Some(Background::Color(CARTE)),
            border: Border { color: alpha(VIOLET_CLAIR, 0.22), width: 1.0, radius: 18.0.into() },
            shadow: Shadow { color: alpha(Color::BLACK, 0.45), offset: Vector::new(0.0, 10.0), blur_radius: 30.0 },
            ..container::Style::default()
        });

        let page = container(column![entete, carte].spacing(20))
            .padding(26)
            .width(Length::Fill)
            .height(Length::Fill)
            .style(|_: &Theme| container::Style {
                background: Some(Background::Gradient(iced::Gradient::Linear(
                    gradient::Linear::new(Radians(std::f32::consts::PI))
                        .add_stop(0.0, Color::from_rgb(0x1E as f32 / 255.0, 0x0C as f32 / 255.0, 0x24 as f32 / 255.0))
                        .add_stop(0.55, NOIR)
                        .add_stop(1.0, NOIR),
                ))),
                text_color: Some(BLANC),
                ..container::Style::default()
            });

        match self.ecran {
            Ecran::Fini { reussi: true, .. } if self.depuis_changement() < DUREE_CONFETTIS => stack![
                page,
                canvas(Confettis { t: self.depuis_changement() }).width(Length::Fill).height(Length::Fill)
            ]
            .into(),
            _ => page.into(),
        }
    }

    fn ecran_actuel(&self, t: f32) -> Element<'_, Message> {
        let dt = self.depuis_changement();
        match &self.ecran {
            Ecran::Recherche => container(
                column![
                    canvas(Logo { t, respire: true, ondes: true }).width(190).height(190),
                    text("Recherche de mises à jour…").font(poppins(Weight::Bold)).size(24),
                    text("Connexion au serveur de PalinGoneOS").size(15).color(GRIS),
                    Space::with_height(12),
                    canvas(Barre { valeur: None, t, couleur_fin: VIOLET_CLAIR }).width(320).height(8),
                ]
                .spacing(8)
                .align_x(Alignment::Center),
            )
            .center(Length::Fill)
            .into(),

            Ecran::AJour { actuelle } => column![
                row![
                    canvas(Badge { genre: Genre::Succes, t: dt }).width(78).height(78),
                    column![
                        titre("Votre système est à jour"),
                        text(format!("PalinGoneOS {actuelle} · rien à faire, tout va bien.")).size(15).color(GRIS),
                    ]
                    .spacing(2),
                ]
                .spacing(18)
                .align_y(Alignment::Center),
                sous_titre("Les nouveautés de votre version"),
                self.panneau_notes(Some(*actuelle)),
                row![horizontal_space(), bouton_secondaire("Vérifier à nouveau", Some(Message::Verifier))],
            ]
            .spacing(16)
            .into(),

            Ecran::Disponible { actuelle, cible } => column![
                row![
                    canvas(Logo { t, respire: false, ondes: false }).width(66).height(66),
                    column![
                        titre("Une mise à jour est prête !"),
                        row![
                            pastille(actuelle.to_string(), false),
                            canvas(Fleche).width(26).height(16),
                            pastille(cible.to_string(), true),
                        ]
                        .spacing(10)
                        .align_y(Alignment::Center),
                    ]
                    .spacing(6),
                ]
                .spacing(18)
                .align_y(Alignment::Center),
                sous_titre("Voici ce qui change"),
                self.panneau_notes(None),
                row![
                    text("Comptez quelques minutes. Gardez l'ordinateur branché et connecté à Internet.")
                        .size(13)
                        .color(GRIS)
                        .width(Length::Fill),
                    bouton_principal("Lancer la mise à jour", Some(Message::Lancer(*cible))),
                ]
                .spacing(16)
                .align_y(Alignment::Center),
            ]
            .spacing(16)
            .into(),

            Ecran::EnCours { cible } => {
                let pourcentage = self.affiche.clamp(0.0, 100.0);
                let valeur = self.suivi.cible().map(|_| pourcentage / 100.0);
                let mut col = column![
                    titre(format!("Mise à jour vers la version {cible}")),
                    text("Vous pouvez continuer à utiliser l'ordinateur pendant ce temps.").size(15).color(GRIS),
                    Space::with_height(6),
                    canvas(Etapes { noms: &suivi::ETAPES, actuelle: self.suivi.etape, toutes_faites: false, t })
                        .width(Length::Fill)
                        .height(64),
                    canvas(Barre { valeur, t, couleur_fin: VIOLET_CLAIR }).width(Length::Fill).height(16),
                    row![
                        text(self.suivi.resume()).size(14).color(GRIS).width(Length::Fill),
                        text(if valeur.is_some() { format!("{pourcentage:.0} %") } else { String::new() })
                            .font(poppins(Weight::Bold))
                            .size(18),
                    ]
                    .align_y(Alignment::Center),
                    text(self.suivi.element.clone()).size(14).color(LILAS),
                ]
                .spacing(10);
                col = col.push(if self.details { self.panneau_journal() } else { vertical_space().into() });
                col.push(row![bouton_lien(if self.details { "Masquer les détails" } else { "Voir les détails" }, Message::Details)]).into()
            }

            Ecran::Fini { cible, reussi: true, redemarrage } => {
                let mut boutons = row![].spacing(12);
                if *redemarrage {
                    boutons = boutons
                        .push(bouton_principal("Redémarrer maintenant", Some(Message::Redemarrer)))
                        .push(bouton_secondaire("Plus tard", Some(Message::Fermer)));
                } else {
                    boutons = boutons.push(bouton_principal("Fermer", Some(Message::Fermer)));
                }
                let mut col = column![
                    vertical_space().height(Length::FillPortion(1)),
                    canvas(Badge { genre: Genre::Succes, t: dt }).width(118).height(118),
                    text("C'est fait !").font(poppins(Weight::Bold)).size(32),
                    text(format!("PalinGoneOS est maintenant en version {cible}.")).size(16).color(BLANC),
                ]
                .spacing(10)
                .align_x(Alignment::Center);
                if *redemarrage {
                    col = col.push(text("Redémarrez l'ordinateur pour profiter de toutes les nouveautés.").size(15).color(LILAS));
                }
                col = col.push(Space::with_height(10)).push(boutons);
                col = col.push(if self.details {
                    Element::from(container(self.panneau_journal()).height(Length::FillPortion(2)))
                } else {
                    vertical_space().height(Length::FillPortion(1)).into()
                });
                col.push(bouton_lien(if self.details { "Masquer les détails" } else { "Voir les détails" }, Message::Details)).into()
            }

            Ecran::Fini { reussi: false, .. } => self.ecran_probleme(
                dt,
                "La mise à jour n'a pas abouti",
                "Votre système n'a pas été modifié : vous pouvez continuer à l'utiliser normalement. \
                 Vérifiez la connexion à Internet, puis réessayez.",
                None,
            ),

            Ecran::EchecVerification { erreur } => self.ecran_probleme(
                dt,
                "Impossible de vérifier les mises à jour",
                "Vérifiez que l'ordinateur est connecté à Internet, puis réessayez.",
                Some(erreur.clone()),
            ),
        }
    }

    fn ecran_probleme(&self, dt: f32, titre_: &'static str, explication: &'static str, erreur: Option<String>) -> Element<'_, Message> {
        let mut col = column![
            row![
                canvas(Badge { genre: Genre::Probleme, t: dt }).width(78).height(78),
                column![titre(titre_), text(explication).size(15).color(GRIS)].spacing(4).width(Length::Fill),
            ]
            .spacing(18)
            .align_y(Alignment::Center),
        ]
        .spacing(16);
        col = col.push(match (&erreur, self.details) {
            (Some(e), true) => panneau(scrollable(text(e.clone()).font(Font::MONOSPACE).size(12).color(GRIS)).height(Length::Fill)),
            (None, true) => self.panneau_journal(),
            _ => vertical_space().into(),
        });
        col.push(
            row![
                bouton_lien(if self.details { "Masquer les détails" } else { "Voir les détails" }, Message::Details),
                horizontal_space(),
                bouton_principal("Réessayer", Some(Message::Verifier)),
            ]
            .align_y(Alignment::Center),
        )
        .into()
    }

    fn panneau_journal(&self) -> Element<'_, Message> {
        panneau(
            scrollable(text(self.journal.join("\n")).font(Font::MONOSPACE).size(12).color(GRIS))
                .id(id_journal())
                .width(Length::Fill)
                .height(Length::Fill),
        )
    }

    /// Les nouveautés : celles de la version installée (`Some`), ou celles à venir (`None`).
    fn panneau_notes(&self, version_installee: Option<Version>) -> Element<'_, Message> {
        let contenu: Element<'_, Message> = match (&self.notes, &self.ecran) {
            (Notes::Chargement, _) => text("Chargement des nouveautés…").size(15).color(GRIS).into(),
            (Notes::Indisponibles, _) => text(
                "Les nouveautés n'ont pas pu être chargées. Vous pouvez quand même lancer la mise à jour : \
                 elle se fera normalement.",
            )
            .size(15)
            .color(GRIS)
            .into(),
            (Notes::Pretes(sections), ecran) => {
                let choisies: Vec<Section> = match (version_installee, ecran) {
                    (Some(v), _) => sections.iter().filter(|s| s.version == v).cloned().collect(),
                    (None, Ecran::Disponible { actuelle, cible }) => nouveautes::entre(sections, *actuelle, *cible),
                    _ => Vec::new(),
                };
                if choisies.is_empty() {
                    text(if version_installee.is_some() {
                        "Aucune nouveauté n'a été écrite pour cette version."
                    } else {
                        "Des améliorations et des correctifs, un peu partout dans le système."
                    })
                    .size(15)
                    .color(GRIS)
                    .into()
                } else {
                    let plusieurs = choisies.len() > 1 || version_installee.is_none();
                    let mut col = column![].spacing(22);
                    for s in choisies {
                        col = col.push(vue_section(s, plusieurs));
                    }
                    scrollable(container(col).padding(iced::Padding { right: 14.0, ..iced::Padding::ZERO }))
                        .height(Length::Fill)
                        .into()
                }
            }
        };
        panneau(contenu)
    }
}

// ---------------------------------------------------------------------------------------
// Petits éléments réutilisés
// ---------------------------------------------------------------------------------------

fn titre<'a>(s: impl text::IntoFragment<'a>) -> Element<'a, Message> {
    text(s).font(poppins(Weight::Bold)).size(25).into()
}

fn sous_titre<'a>(s: &'a str) -> Element<'a, Message> {
    text(s).font(poppins(Weight::Medium)).size(15).color(LILAS).into()
}

fn texte_riche(s: &str, taille: f32, couleur: Color) -> Element<'static, Message> {
    let spans: Vec<text::Span<'static, Message, Font>> = nouveautes::morceaux(s)
        .into_iter()
        .map(|(bout, gras)| {
            span(bout)
                .font(if gras { poppins(Weight::Bold) } else { POPPINS })
                .color(if gras { BLANC } else { couleur })
        })
        .collect();
    rich_text(spans).size(taille).line_height(1.5).into()
}

fn vue_section(s: Section, avec_titre: bool) -> Element<'static, Message> {
    let mut col = column![].spacing(10);
    if avec_titre {
        col = col.push(
            row![
                text(format!("Version {}", s.version)).font(poppins(Weight::Bold)).size(17).color(VIOLET_CLAIR),
                text(s.date.clone()).size(13).color(GRIS),
            ]
            .spacing(12)
            .align_y(Alignment::Center),
        );
    }
    for bloc in &s.blocs {
        col = col.push(match bloc {
            Bloc::Paragraphe(p) => texte_riche(p, 15.5, alpha(BLANC, 0.92)),
            Bloc::Puce(p) => row![
                // La puce reste en face de la première ligne, même si le texte en fait plusieurs.
                column![
                    Space::with_height(9),
                    container(Space::new(7, 7)).style(|_: &Theme| container::Style {
                        background: Some(Background::Color(VIOLET_CLAIR)),
                        border: border::rounded(2),
                        ..container::Style::default()
                    }),
                ],
                texte_riche(p, 15.5, alpha(BLANC, 0.92)),
            ]
            .spacing(12)
            .into(),
        });
    }
    col.into()
}

fn panneau<'a>(contenu: impl Into<Element<'a, Message>>) -> Element<'a, Message> {
    container(contenu)
        .padding(20)
        .width(Length::Fill)
        .height(Length::Fill)
        .style(|_: &Theme| container::Style {
            background: Some(Background::Color(Color::from_rgb(0x10 as f32 / 255.0, 0x0D as f32 / 255.0, 0x14 as f32 / 255.0))),
            border: Border { color: PISTE, width: 1.0, radius: 14.0.into() },
            ..container::Style::default()
        })
        .into()
}

fn pastille(s: String, forte: bool) -> Element<'static, Message> {
    container(text(s).font(poppins(Weight::Medium)).size(13).color(if forte { BLANC } else { LILAS }))
        .padding([5, 14])
        .style(move |_: &Theme| container::Style {
            background: Some(Background::Color(if forte { VIOLET } else { alpha(VIOLET, 0.18) })),
            border: Border { color: alpha(VIOLET_CLAIR, if forte { 0.9 } else { 0.45 }), width: 1.0, radius: 20.0.into() },
            ..container::Style::default()
        })
        .into()
}

fn bouton_principal(s: &str, message: Option<Message>) -> Element<'_, Message> {
    button(text(s).font(poppins(Weight::Bold)).size(16).color(BLANC))
        .padding([13, 26])
        .on_press_maybe(message)
        .style(|_: &Theme, etat| {
            let (haut, bas) = match etat {
                button::Status::Hovered => (Color::from_rgb(0.80, 0.38, 0.80), VIOLET_CLAIR),
                button::Status::Pressed => (VIOLET, VIOLET),
                _ => (VIOLET_CLAIR, VIOLET),
            };
            button::Style {
                background: Some(Background::Gradient(iced::Gradient::Linear(
                    gradient::Linear::new(Radians(std::f32::consts::PI)).add_stop(0.0, haut).add_stop(1.0, bas),
                ))),
                text_color: BLANC,
                border: Border { color: alpha(LILAS, 0.35), width: 1.0, radius: 14.0.into() },
                shadow: Shadow { color: alpha(VIOLET, 0.55), offset: Vector::new(0.0, 6.0), blur_radius: 18.0 },
            }
        })
        .into()
}

fn bouton_secondaire(s: &str, message: Option<Message>) -> Element<'_, Message> {
    button(text(s).font(poppins(Weight::Medium)).size(15).color(BLANC))
        .padding([12, 22])
        .on_press_maybe(message)
        .style(|_: &Theme, etat| button::Style {
            background: Some(Background::Color(alpha(BLANC, if matches!(etat, button::Status::Hovered) { 0.11 } else { 0.06 }))),
            text_color: BLANC,
            border: Border { color: alpha(BLANC, 0.16), width: 1.0, radius: 14.0.into() },
            shadow: Shadow::default(),
        })
        .into()
}

fn bouton_lien(s: &str, message: Message) -> Element<'_, Message> {
    button(text(s).size(14))
        .padding([6, 2])
        .on_press(message)
        .style(|_: &Theme, etat| button::Style {
            background: None,
            text_color: if matches!(etat, button::Status::Hovered) { BLANC } else { LILAS },
            border: Border::default(),
            shadow: Shadow::default(),
        })
        .into()
}

#[cfg(test)]
mod tests {
    use super::depot_github;

    #[test]
    fn adresse_github() {
        assert_eq!(depot_github("https://github.com/PalinGone-Master/PalinGoneOS\n").as_deref(), Some("PalinGone-Master/PalinGoneOS"));
        assert_eq!(depot_github("https://github.com/PalinGone-Master/PalinGoneOS.git").as_deref(), Some("PalinGone-Master/PalinGoneOS"));
        assert_eq!(depot_github("git@github.com:PalinGone-Master/PalinGoneOS.git").as_deref(), Some("PalinGone-Master/PalinGoneOS"));
        assert_eq!(depot_github("https://gitlab.com/a/b"), None);
    }
}
