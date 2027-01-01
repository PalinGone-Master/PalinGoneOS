//! Tout ce qui est dessiné et animé : le logo qui respire, la barre de progression,
//! les étapes, la coche de fin, les confettis et le voile des fondus.

use crate::logo;
use iced::alignment;
use iced::mouse;
use iced::widget::canvas::{self, Frame, Geometry, Path, Program, Stroke};
use iced::{Color, Font, Pixels, Point, Rectangle, Renderer, Size, Theme, Vector};
use std::f32::consts::{PI, TAU};

pub const VIOLET: Color = Color::from_rgb(0x7A as f32 / 255.0, 0.0, 0x7A as f32 / 255.0);
pub const VIOLET_CLAIR: Color = Color::from_rgb(0xB2 as f32 / 255.0, 0x4A as f32 / 255.0, 0xB2 as f32 / 255.0);
pub const LILAS: Color = Color::from_rgb(0xE3 as f32 / 255.0, 0xA9 as f32 / 255.0, 0xE3 as f32 / 255.0);
pub const NOIR: Color = Color::from_rgb(0x0B as f32 / 255.0, 0x0A as f32 / 255.0, 0x0E as f32 / 255.0);
pub const CARTE: Color = Color::from_rgb(0x16 as f32 / 255.0, 0x12 as f32 / 255.0, 0x1B as f32 / 255.0);
pub const PISTE: Color = Color::from_rgb(0x2A as f32 / 255.0, 0x22 as f32 / 255.0, 0x31 as f32 / 255.0);
pub const BLANC: Color = Color::from_rgb(0xF7 as f32 / 255.0, 0xF3 as f32 / 255.0, 0xF8 as f32 / 255.0);
pub const GRIS: Color = Color::from_rgb(0x9A as f32 / 255.0, 0x8F as f32 / 255.0, 0xA3 as f32 / 255.0);
pub const VERT: Color = Color::from_rgb(0x3C as f32 / 255.0, 0xB3 as f32 / 255.0, 0x71 as f32 / 255.0);
pub const ROUGE: Color = Color::from_rgb(0xD9 as f32 / 255.0, 0x4A as f32 / 255.0, 0x64 as f32 / 255.0);
pub const OR: Color = Color::from_rgb(0xF2 as f32 / 255.0, 0xC2 as f32 / 255.0, 0x4B as f32 / 255.0);

pub const POPPINS: Font = Font::with_name("Poppins");

pub fn poppins(poids: iced::font::Weight) -> Font {
    Font { weight: poids, ..POPPINS }
}

pub fn alpha(c: Color, a: f32) -> Color {
    Color { a: c.a * a.clamp(0.0, 1.0), ..c }
}

/// Courbe douce : démarre vite, finit lentement.
pub fn adoucir(x: f32) -> f32 {
    let x = x.clamp(0.0, 1.0);
    1.0 - (1.0 - x).powi(3)
}

fn polygone(b: &mut canvas::path::Builder, points: &[(f32, f32)], centre: Point, echelle: f32) {
    for (i, (x, y)) in points.iter().enumerate() {
        let p = Point::new(centre.x + x * echelle, centre.y + y * echelle);
        if i == 0 {
            b.move_to(p);
        } else {
            b.line_to(p);
        }
    }
    b.close();
}

fn rectangle_arrondi(haut_gauche: Point, taille: Size, rayon: f32) -> Path {
    let r = rayon.min(taille.height / 2.0).min(taille.width / 2.0).max(0.0);
    let (x, y, w, h) = (haut_gauche.x, haut_gauche.y, taille.width, taille.height);
    // Coins en courbes de Bézier (k : approximation classique du quart de cercle).
    // (Builder::arc commencerait un nouveau morceau de chemin à chaque coin.)
    let k = r * 0.552_284_8;
    Path::new(|b| {
        b.move_to(Point::new(x + r, y));
        b.line_to(Point::new(x + w - r, y));
        b.bezier_curve_to(Point::new(x + w - r + k, y), Point::new(x + w, y + r - k), Point::new(x + w, y + r));
        b.line_to(Point::new(x + w, y + h - r));
        b.bezier_curve_to(Point::new(x + w, y + h - r + k), Point::new(x + w - r + k, y + h), Point::new(x + w - r, y + h));
        b.line_to(Point::new(x + r, y + h));
        b.bezier_curve_to(Point::new(x + r - k, y + h), Point::new(x, y + h - r + k), Point::new(x, y + h - r));
        b.line_to(Point::new(x, y + r));
        b.bezier_curve_to(Point::new(x, y + r - k), Point::new(x + r - k, y), Point::new(x + r, y));
        b.close();
    })
}

/// Dessine le losange et le P, centrés sur `centre`, le losange faisant `taille` de large.
fn dessiner_logo(frame: &mut Frame, centre: Point, taille: f32, opacite: f32) {
    let echelle = taille / 2.0 / 0.93;
    let losange = Path::new(|b| polygone(b, logo::LOSANGE, centre, echelle));
    frame.fill(&losange, alpha(VIOLET, opacite));
    // Reflet très léger sur le haut du losange.
    let reflet = Path::new(|b| polygone(b, logo::LOSANGE, Point::new(centre.x, centre.y - taille * 0.04), echelle * 0.9));
    frame.fill(&reflet, alpha(Color::from_rgb(0.62, 0.12, 0.62), 0.35 * opacite));
    frame.fill(&Path::new(|b| polygone(b, logo::P, centre, echelle)), alpha(BLANC, opacite));
    frame.fill(&Path::new(|b| polygone(b, logo::COMPTEUR_P, centre, echelle)), alpha(VIOLET, opacite));
}

// ---------------------------------------------------------------------------------------
// Le logo qui respire
// ---------------------------------------------------------------------------------------

pub struct Logo {
    pub t: f32,
    /// Le losange grossit et rapetisse doucement.
    pub respire: bool,
    /// Des ondes violettes partent du logo (recherche, mise à jour en cours).
    pub ondes: bool,
}

impl<M> Program<M> for Logo {
    type State = ();

    fn draw(&self, _: &(), renderer: &Renderer, _: &Theme, bounds: Rectangle, _: mouse::Cursor) -> Vec<Geometry> {
        let mut frame = Frame::new(renderer, bounds.size());
        let centre = frame.center();
        let cote = bounds.width.min(bounds.height);
        let base = if self.ondes { cote * 0.56 } else { cote * 0.96 };

        if self.ondes {
            for k in 0..3 {
                let p = (self.t / 2.6 + k as f32 / 3.0).fract();
                let taille = base * (1.0 + 0.75 * adoucir(p));
                let echelle = taille / 2.0 / 0.93;
                let onde = Path::new(|b| polygone(b, logo::LOSANGE, centre, echelle));
                frame.stroke(&onde, Stroke::default().with_color(alpha(VIOLET_CLAIR, (1.0 - p) * 0.55)).with_width(2.0));
            }
        }

        let souffle = if self.respire { 1.0 + 0.045 * (self.t * TAU / 2.6).sin() } else { 1.0 };
        let taille = base * souffle;
        // Halo doux derrière le losange.
        if self.respire {
            for (i, a) in [0.10_f32, 0.06, 0.03].iter().enumerate() {
                let t = taille * (1.08 + 0.08 * i as f32);
                let echelle = t / 2.0 / 0.93;
                let halo = Path::new(|b| polygone(b, logo::LOSANGE, centre, echelle));
                frame.fill(&halo, alpha(VIOLET_CLAIR, *a * (0.8 + 0.2 * (self.t * TAU / 2.6).sin())));
            }
        }
        dessiner_logo(&mut frame, centre, taille, 1.0);
        vec![frame.into_geometry()]
    }
}

// ---------------------------------------------------------------------------------------
// La barre de progression
// ---------------------------------------------------------------------------------------

pub struct Barre {
    /// De 0 à 1, ou `None` : on ne sait pas encore (va-et-vient).
    pub valeur: Option<f32>,
    pub t: f32,
    pub couleur_fin: Color,
}

impl<M> Program<M> for Barre {
    type State = ();

    fn draw(&self, _: &(), renderer: &Renderer, _: &Theme, bounds: Rectangle, _: mouse::Cursor) -> Vec<Geometry> {
        let mut frame = Frame::new(renderer, bounds.size());
        let (w, h) = (bounds.width, bounds.height);
        let r = h / 2.0;
        frame.fill(&rectangle_arrondi(Point::ORIGIN, Size::new(w, h), r), PISTE);

        let (debut, largeur) = match self.valeur {
            Some(v) => (0.0, (w * v.clamp(0.0, 1.0)).max(if v > 0.0 { h } else { 0.0 })),
            None => {
                // Va-et-vient doux d'un bout à l'autre.
                let l = w * 0.28;
                let p = (self.t / 1.6 * PI).sin() * 0.5 + 0.5;
                let p = p * p * (3.0 - 2.0 * p);
                ((w - l) * p, l)
            }
        };
        if largeur > 0.0 {
            let zone = rectangle_arrondi(Point::new(debut, 0.0), Size::new(largeur, h), r);
            frame.fill(&zone, VIOLET);
            // Moitié haute un peu plus claire : effet « bombé ».
            let haut = rectangle_arrondi(Point::new(debut, 0.0), Size::new(largeur, h * 0.55), r.min(h * 0.27));
            frame.fill(&haut, alpha(self.couleur_fin, 0.55));
            // Reflet qui glisse sur la partie remplie.
            if self.valeur.is_some() && largeur > h * 3.0 {
                let p = (self.t / 1.8).fract();
                let lr = (largeur * 0.22).min(110.0);
                let x = debut - lr + (largeur + lr) * p;
                let x0 = x.max(debut + r);
                let x1 = (x + lr).min(debut + largeur - r);
                if x1 > x0 {
                    const N: usize = 16;
                    let pas = (x1 - x0) / N as f32;
                    for k in 0..N {
                        let milieu = (k as f32 + 0.5) / N as f32;
                        let a = 0.16 * (milieu * std::f32::consts::PI).sin().powi(2);
                        frame.fill_rectangle(Point::new(x0 + pas * k as f32, 0.0), Size::new(pas + 0.3, h), alpha(BLANC, a));
                    }
                }
            }
        }
        vec![frame.into_geometry()]
    }
}

// ---------------------------------------------------------------------------------------
// Les étapes (Préparation → Téléchargement → Installation → Activation)
// ---------------------------------------------------------------------------------------

pub struct Etapes {
    pub noms: &'static [&'static str],
    pub actuelle: usize,
    pub toutes_faites: bool,
    pub t: f32,
}

fn coche(frame: &mut Frame, centre: Point, r: f32, avancement: f32, couleur: Color, epaisseur: f32) {
    let pts = [(-0.42, 0.02), (-0.12, 0.32), (0.44, -0.28)];
    let p = |i: usize| Point::new(centre.x + pts[i].0 * r, centre.y + pts[i].1 * r);
    let l1 = ((pts[1].0 - pts[0].0) as f32).hypot(pts[1].1 - pts[0].1);
    let l2 = ((pts[2].0 - pts[1].0) as f32).hypot(pts[2].1 - pts[1].1);
    let total = l1 + l2;
    let fait = total * avancement.clamp(0.0, 1.0);
    let chemin = Path::new(|b| {
        b.move_to(p(0));
        if fait <= l1 {
            let k = fait / l1;
            b.line_to(Point::new(p(0).x + (p(1).x - p(0).x) * k, p(0).y + (p(1).y - p(0).y) * k));
        } else {
            b.line_to(p(1));
            let k = (fait - l1) / l2;
            b.line_to(Point::new(p(1).x + (p(2).x - p(1).x) * k, p(1).y + (p(2).y - p(1).y) * k));
        }
    });
    if avancement > 0.0 {
        frame.stroke(
            &chemin,
            Stroke::default()
                .with_color(couleur)
                .with_width(epaisseur)
                .with_line_cap(canvas::LineCap::Round)
                .with_line_join(canvas::LineJoin::Round),
        );
    }
}

impl<M> Program<M> for Etapes {
    type State = ();

    fn draw(&self, _: &(), renderer: &Renderer, _: &Theme, bounds: Rectangle, _: mouse::Cursor) -> Vec<Geometry> {
        let mut frame = Frame::new(renderer, bounds.size());
        let n = self.noms.len();
        let r = 13.0;
        let y = r + 4.0;
        let pas = bounds.width / n as f32;
        let x = |i: usize| pas * (i as f32 + 0.5);

        for i in 0..n.saturating_sub(1) {
            let faite = self.toutes_faites || i < self.actuelle;
            let trait_ = Path::line(Point::new(x(i) + r + 6.0, y), Point::new(x(i + 1) - r - 6.0, y));
            frame.stroke(&trait_, Stroke::default().with_color(if faite { VIOLET_CLAIR } else { PISTE }).with_width(3.0).with_line_cap(canvas::LineCap::Round));
        }

        for (i, nom) in self.noms.iter().enumerate() {
            let c = Point::new(x(i), y);
            let faite = self.toutes_faites || i < self.actuelle;
            let en_cours = !self.toutes_faites && i == self.actuelle;
            if faite {
                frame.fill(&Path::circle(c, r), VIOLET);
                coche(&mut frame, c, r * 0.9, 1.0, BLANC, 2.4);
            } else if en_cours {
                let p = (self.t / 1.4).fract();
                frame.fill(&Path::circle(c, r + 9.0 * p), alpha(VIOLET_CLAIR, 0.35 * (1.0 - p)));
                frame.fill(&Path::circle(c, r), VIOLET);
                frame.fill(&Path::circle(c, r * 0.36 * (1.0 + 0.15 * (self.t * TAU / 1.4).sin())), BLANC);
            } else {
                frame.stroke(&Path::circle(c, r - 1.0), Stroke::default().with_color(PISTE).with_width(2.0));
            }
            frame.fill_text(canvas::Text {
                content: nom.to_string(),
                position: Point::new(c.x, y + r + 10.0),
                color: if en_cours { BLANC } else if faite { LILAS } else { GRIS },
                size: Pixels(13.0),
                font: poppins(if en_cours { iced::font::Weight::Bold } else { iced::font::Weight::Normal }),
                horizontal_alignment: alignment::Horizontal::Center,
                vertical_alignment: alignment::Vertical::Top,
                ..canvas::Text::default()
            });
        }
        vec![frame.into_geometry()]
    }
}

// ---------------------------------------------------------------------------------------
// Le badge de fin (coche qui se dessine, ou point d'exclamation)
// ---------------------------------------------------------------------------------------

pub enum Genre {
    Succes,
    Probleme,
}

pub struct Badge {
    pub genre: Genre,
    pub t: f32,
}

impl<M> Program<M> for Badge {
    type State = ();

    fn draw(&self, _: &(), renderer: &Renderer, _: &Theme, bounds: Rectangle, _: mouse::Cursor) -> Vec<Geometry> {
        let mut frame = Frame::new(renderer, bounds.size());
        let c = frame.center();
        // Place pour le halo (1,18 × le rayon) et le rebond, sans sortir du dessin.
        let cote = bounds.width.min(bounds.height) / 2.0 / 1.32;
        // Rebond à l'apparition.
        let p = (self.t / 0.45).clamp(0.0, 1.0);
        let rebond = 1.0 + 0.12 * (p * PI).sin() * (1.0 - p);
        let r = cote * adoucir(p) * rebond;
        let (c1, c2) = match self.genre {
            Genre::Succes => (VIOLET_CLAIR, VIOLET),
            Genre::Probleme => (ROUGE, Color::from_rgb(0.6, 0.18, 0.3)),
        };
        if r > 0.5 {
            frame.fill(&Path::circle(c, r * 1.18), alpha(c1, 0.16));
            frame.fill(&Path::circle(c, r), c2);
            frame.fill(&Path::circle(Point::new(c.x, c.y - r * 0.12), r * 0.86), alpha(c1, 0.55));
        }
        match self.genre {
            Genre::Succes => coche(&mut frame, c, cote * 0.78, adoucir((self.t - 0.3) / 0.5), BLANC, cote * 0.16),
            Genre::Probleme => {
                let a = adoucir((self.t - 0.25) / 0.3);
                if a > 0.0 {
                    let trait_ = Path::line(Point::new(c.x, c.y - cote * 0.42), Point::new(c.x, c.y + cote * 0.1));
                    frame.stroke(&trait_, Stroke::default().with_color(alpha(BLANC, a)).with_width(cote * 0.17).with_line_cap(canvas::LineCap::Round));
                    frame.fill(&Path::circle(Point::new(c.x, c.y + cote * 0.4), cote * 0.1), alpha(BLANC, a));
                }
            }
        }
        vec![frame.into_geometry()]
    }
}

// ---------------------------------------------------------------------------------------
// Les confettis (par-dessus toute la fenêtre, quelques secondes)
// ---------------------------------------------------------------------------------------

pub const DUREE_CONFETTIS: f32 = 5.0;

pub struct Confettis {
    pub t: f32,
}

/// Petit générateur pseudo-aléatoire : toujours les mêmes confettis, sans dépendance.
fn hasard(i: u32, k: u32) -> f32 {
    let mut x = i.wrapping_mul(0x9E37_79B9) ^ k.wrapping_mul(0x85EB_CA6B);
    x ^= x >> 16;
    x = x.wrapping_mul(0x7FEB_352D);
    x ^= x >> 15;
    x = x.wrapping_mul(0x846C_A68B);
    x ^= x >> 16;
    (x & 0xFFFF) as f32 / 65535.0
}

impl<M> Program<M> for Confettis {
    type State = ();

    fn draw(&self, _: &(), renderer: &Renderer, _: &Theme, bounds: Rectangle, _: mouse::Cursor) -> Vec<Geometry> {
        let mut frame = Frame::new(renderer, bounds.size());
        if self.t >= DUREE_CONFETTIS {
            return vec![frame.into_geometry()];
        }
        let couleurs = [VIOLET, VIOLET_CLAIR, LILAS, BLANC, OR, VIOLET_CLAIR];
        let fondu = (DUREE_CONFETTIS - self.t).clamp(0.0, 1.0);
        for i in 0..110u32 {
            let depart = hasard(i, 1) * 0.9;
            let t = self.t - depart;
            if t < 0.0 {
                continue;
            }
            let x0 = hasard(i, 2) * bounds.width;
            let vitesse = 140.0 + 170.0 * hasard(i, 3);
            let y = -20.0 + t * vitesse + 0.5 * 40.0 * t * t;
            if y > bounds.height + 20.0 {
                continue;
            }
            let balancement = (t * (1.5 + 2.0 * hasard(i, 4)) + hasard(i, 5) * TAU).sin() * (14.0 + 18.0 * hasard(i, 6));
            let x = x0 + balancement;
            let angle = t * (2.0 + 6.0 * hasard(i, 7)) + hasard(i, 8) * TAU;
            let couleur = alpha(couleurs[(i as usize) % couleurs.len()], fondu);
            let (w, h) = (6.0 + 5.0 * hasard(i, 9), 3.0 + 4.0 * hasard(i, 10));
            // Effet « papier qui tourne » : la largeur apparente oscille.
            let w = w * (angle * 1.3).cos().abs().max(0.25);
            frame.with_save(|f| {
                f.translate(Vector::new(x, y));
                f.rotate(angle);
                if i % 3 == 0 {
                    f.fill(&Path::circle(Point::ORIGIN, h * 0.7), couleur);
                } else {
                    f.fill_rectangle(Point::new(-w / 2.0, -h / 2.0), Size::new(w, h), couleur);
                }
            });
        }
        vec![frame.into_geometry()]
    }
}

// ---------------------------------------------------------------------------------------
// Le voile des fondus (par-dessus la carte, s'efface en quelques dixièmes de seconde)
// ---------------------------------------------------------------------------------------

pub struct Voile {
    pub opacite: f32,
    pub couleur: Color,
}

impl<M> Program<M> for Voile {
    type State = ();

    fn draw(&self, _: &(), renderer: &Renderer, _: &Theme, bounds: Rectangle, _: mouse::Cursor) -> Vec<Geometry> {
        let mut frame = Frame::new(renderer, bounds.size());
        if self.opacite > 0.0 {
            frame.fill_rectangle(Point::ORIGIN, bounds.size(), alpha(self.couleur, self.opacite));
        }
        vec![frame.into_geometry()]
    }
}

// ---------------------------------------------------------------------------------------
// Une petite flèche (→), dessinée : la police n'a pas ce caractère
// ---------------------------------------------------------------------------------------

pub struct Fleche;

impl<M> Program<M> for Fleche {
    type State = ();

    fn draw(&self, _: &(), renderer: &Renderer, _: &Theme, bounds: Rectangle, _: mouse::Cursor) -> Vec<Geometry> {
        let mut frame = Frame::new(renderer, bounds.size());
        let (w, h) = (bounds.width, bounds.height);
        let trait_ = Stroke::default().with_color(VIOLET_CLAIR).with_width(2.2).with_line_cap(canvas::LineCap::Round);
        frame.stroke(&Path::line(Point::new(w * 0.15, h / 2.0), Point::new(w * 0.85, h / 2.0)), trait_.clone());
        frame.stroke(
            &Path::new(|b| {
                b.move_to(Point::new(w * 0.58, h * 0.25));
                b.line_to(Point::new(w * 0.85, h / 2.0));
                b.line_to(Point::new(w * 0.58, h * 0.75));
            }),
            trait_.with_line_join(canvas::LineJoin::Round),
        );
        vec![frame.into_geometry()]
    }
}
