//! Suivi d'une mise à jour, à partir des lignes du journal du service
//! `palingoneos-update@VERSION.service` (voir palingoneos-update.nix) :
//!
//!   ==> Téléchargement de la version 31.02        (lignes du script)
//!   ==> Construction et activation du système
//!   @progres 12 60 0 3                            (logiciels : téléchargés / à télécharger,
//!                                                  préparés / à préparer)
//!   @element copying path '/nix/store/…-firefox-147.0' from '…'
//!   activating the configuration...               (mise en service)
//!   ==> Mise à jour terminée

use std::time::Instant;

pub const ETAPES: [&str; 4] = ["Préparation", "Téléchargement", "Installation", "Activation"];

#[derive(Debug, Clone)]
pub struct Suivi {
    pub etape: usize,
    pub copies: (u64, u64),
    pub constructions: (u64, u64),
    pub element: String,
    debut_activation: Option<Instant>,
}

impl Default for Suivi {
    fn default() -> Self {
        Self {
            etape: 0,
            copies: (0, 0),
            constructions: (0, 0),
            element: "Connexion au serveur de PalinGoneOS…".into(),
            debut_activation: None,
        }
    }
}

/// « /nix/store/abcd…-firefox-147.0.drv » → « firefox-147.0 ».
fn nom_du_store(texte: &str) -> Option<String> {
    let debut = texte.find("/nix/store/")? + "/nix/store/".len();
    let reste = &texte[debut..];
    let fin = reste.find(|c: char| c == '\'' || c == '"' || c.is_whitespace()).unwrap_or(reste.len());
    let chemin = &reste[..fin];
    let nom = chemin.split_once('-').map(|(_, n)| n)?;
    let nom = nom.split('/').next()?;
    Some(nom.trim_end_matches(".drv").to_string())
}

/// Traduit une ligne du journal pour la fenêtre « Détails ». `None` : ligne à ne pas montrer.
pub fn traduire(ligne: &str) -> Option<String> {
    if ligne.starts_with("@progres") {
        return None;
    }
    if let Some(texte) = ligne.strip_prefix("@element ") {
        let nom = nom_du_store(texte)?;
        return Some(if texte.starts_with("building") {
            format!("Préparation : {nom}")
        } else {
            format!("Téléchargement : {nom}")
        });
    }
    let l = ligne.trim();
    let traductions = [
        ("==> ", ""),
        ("building the system configuration", "Lecture de la configuration de PalinGoneOS…"),
        ("activating the configuration", "Mise en service du nouveau système…"),
        ("setting up /etc", "Préparation des réglages du système…"),
        ("reloading user units", "Rechargement des services de la session…"),
        ("restarting sysinit-reactivation.target", "Redémarrage des services du système…"),
        ("updating GRUB", "Mise à jour du menu de démarrage…"),
    ];
    for (debut, fr) in traductions {
        if let Some(reste) = l.strip_prefix(debut) {
            return Some(if fr.is_empty() { reste.to_string() } else { fr.to_string() });
        }
    }
    Some(l.to_string())
}

impl Suivi {
    pub fn lire(&mut self, ligne: &str) {
        let l = ligne.trim();
        if let Some(chiffres) = l.strip_prefix("@progres ") {
            let n: Vec<u64> = chiffres.split_whitespace().filter_map(|x| x.parse().ok()).collect();
            if let [a, b, c, d] = n[..] {
                self.copies = (a, b);
                self.constructions = (c, d);
                if self.etape < 3 {
                    self.etape = if b > 0 && a < b { 1 } else if b + d > 0 { 2 } else { self.etape.max(1) };
                }
            }
        } else if l.starts_with("@element ") {
            if let Some(t) = traduire(l) {
                self.element = t;
            }
        } else if l.starts_with("==> Téléchargement de la version") {
            self.etape = 0;
            self.element = "Téléchargement de la nouvelle version…".into();
        } else if l.starts_with("==> Construction") {
            self.etape = self.etape.max(1);
            self.element = "Lecture de la configuration de PalinGoneOS…".into();
        } else if l.starts_with("activating the configuration") || l.starts_with("setting up /etc") {
            self.etape = 3;
            self.element = "Mise en service du nouveau système…".into();
            self.debut_activation.get_or_insert_with(Instant::now);
        }
    }

    /// Pourcentage visé (0 à 100), ou `None` tant que l'avancement n'est pas connu.
    pub fn cible(&self) -> Option<f32> {
        let fait = (self.copies.0 + self.constructions.0) as f32;
        let total = (self.copies.1 + self.constructions.1) as f32;
        match self.etape {
            0 => Some(2.0),
            1 | 2 if total > 0.0 => Some(5.0 + 85.0 * (fait / total).min(1.0)),
            1 | 2 => None,
            _ => {
                // Activation : de 92 à 99 % en une minute environ, sans jamais finir seule.
                let t = self.debut_activation.map(|d| d.elapsed().as_secs_f32()).unwrap_or(0.0);
                Some(92.0 + 7.0 * (1.0 - (-t / 25.0).exp()))
            }
        }
    }

    pub fn resume(&self) -> String {
        let (d, t) = self.copies;
        let (cd, ct) = self.constructions;
        match (t, ct) {
            (0, 0) => self.element.clone(),
            (t, 0) => format!("{d} / {t} logiciels téléchargés"),
            (0, ct) => format!("{cd} / {ct} éléments préparés"),
            (t, ct) => format!("{d} / {t} logiciels téléchargés · {cd} / {ct} préparés"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn noms() {
        assert_eq!(
            traduire("@element copying path '/nix/store/0123456789abcdfghijklmnpqrsvwxyz-firefox-147.0' from 'https://cache.nixos.org'"),
            Some("Téléchargement : firefox-147.0".into())
        );
        assert_eq!(
            traduire("@element building '/nix/store/0123456789abcdfghijklmnpqrsvwxyz-etc.drv'"),
            Some("Préparation : etc".into())
        );
        assert_eq!(traduire("@progres 1 2 3 4"), None);
        assert_eq!(traduire("==> Mise à jour terminée"), Some("Mise à jour terminée".into()));
    }

    #[test]
    fn etapes_et_pourcentage() {
        let mut s = Suivi::default();
        s.lire("==> Téléchargement de la version 31.02");
        assert_eq!((s.etape, s.cible()), (0, Some(2.0)));
        s.lire("==> Construction et activation du système (patience…)");
        assert_eq!((s.etape, s.cible()), (1, None));
        s.lire("@progres 0 10 0 0");
        assert_eq!((s.etape, s.cible()), (1, Some(5.0)));
        s.lire("@progres 10 10 1 2");
        assert_eq!(s.etape, 2);
        let p = s.cible().unwrap();
        assert!((p - (5.0 + 85.0 * 11.0 / 12.0)).abs() < 0.01, "{p}");
        s.lire("activating the configuration...");
        assert_eq!(s.etape, 3);
        assert!(s.cible().unwrap() >= 92.0);
        s.lire("@progres 10 10 2 2");
        assert_eq!(s.etape, 3, "l'activation ne recule pas");
    }
}
