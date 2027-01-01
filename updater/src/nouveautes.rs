//! Lecture de NOUVEAUTES.md : les textes écrits pour chaque version.
//!
//!     ## 31.02 — 15 janvier 2027
//!
//!     Un petit texte, écrit simplement.
//!
//!     - une liste à puces
//!     - **du gras**
//!
//! Les commentaires HTML (<!-- … -->) et le titre « # … » ne sont jamais affichés.

use crate::version::Version;

#[derive(Debug, Clone, PartialEq)]
pub enum Bloc {
    Paragraphe(String),
    Puce(String),
}

#[derive(Debug, Clone, PartialEq)]
pub struct Section {
    pub version: Version,
    pub date: String,
    pub blocs: Vec<Bloc>,
}

fn sans_commentaires(texte: &str) -> String {
    let mut reste = texte;
    let mut sortie = String::with_capacity(texte.len());
    while let Some(debut) = reste.find("<!--") {
        sortie.push_str(&reste[..debut]);
        match reste[debut..].find("-->") {
            Some(fin) => reste = &reste[debut + fin + 3..],
            None => {
                reste = "";
                break;
            }
        }
    }
    sortie.push_str(reste);
    sortie
}

pub fn lire(texte: &str) -> Vec<Section> {
    let mut sections: Vec<Section> = Vec::new();
    let mut paragraphe = String::new();

    fn finir(paragraphe: &mut String, sections: &mut [Section]) {
        if let Some(section) = sections.last_mut() {
            if !paragraphe.trim().is_empty() {
                section.blocs.push(Bloc::Paragraphe(paragraphe.trim().to_string()));
            }
        }
        paragraphe.clear();
    }

    for ligne in sans_commentaires(texte).lines() {
        let l = ligne.trim_end();
        if let Some(titre) = l.strip_prefix("## ") {
            finir(&mut paragraphe, &mut sections);
            let titre = titre.trim();
            let (numero, date) = match titre.split_once(char::is_whitespace) {
                Some((n, d)) => (n, d.trim().trim_start_matches(['—', '–', '-', '·']).trim()),
                None => (titre, ""),
            };
            if let Some(version) = Version::parse(numero) {
                sections.push(Section { version, date: date.to_string(), blocs: Vec::new() });
            }
            continue;
        }
        if l.starts_with("# ") {
            finir(&mut paragraphe, &mut sections);
            continue;
        }
        let t = l.trim_start();
        if let Some(puce) = t.strip_prefix("- ").or_else(|| t.strip_prefix("* ")) {
            finir(&mut paragraphe, &mut sections);
            if let Some(section) = sections.last_mut() {
                section.blocs.push(Bloc::Puce(puce.trim().to_string()));
            }
        } else if t.is_empty() {
            finir(&mut paragraphe, &mut sections);
        } else if matches!(sections.last().and_then(|s| s.blocs.last()), Some(Bloc::Puce(_))) && paragraphe.is_empty() && l.starts_with("  ") {
            // Suite d'une puce sur la ligne suivante (indentée).
            if let Some(Bloc::Puce(p)) = sections.last_mut().and_then(|s| s.blocs.last_mut()) {
                p.push(' ');
                p.push_str(t);
            }
        } else {
            if !paragraphe.is_empty() {
                paragraphe.push(' ');
            }
            paragraphe.push_str(t);
        }
    }
    finir(&mut paragraphe, &mut sections);
    sections
}

/// Les sections à montrer pour passer de `actuelle` à `cible` : les plus récentes d'abord.
pub fn entre(sections: &[Section], actuelle: Version, cible: Version) -> Vec<Section> {
    let mut choisies: Vec<Section> = sections
        .iter()
        .filter(|s| s.version > actuelle && s.version <= cible)
        .cloned()
        .collect();
    choisies.sort_by(|a, b| b.version.cmp(&a.version));
    choisies
}

/// Découpe « du **gras** ici » en morceaux (texte, gras ?).
pub fn morceaux(texte: &str) -> Vec<(String, bool)> {
    let mut sortie = Vec::new();
    for (i, bout) in texte.split("**").enumerate() {
        if !bout.is_empty() {
            sortie.push((bout.replace('`', ""), i % 2 == 1));
        }
    }
    sortie
}

#[cfg(test)]
mod tests {
    use super::*;

    const EXEMPLE: &str = "# Nouveautés de PalinGoneOS\n\n<!--\n  ## 31.99 — exemple\n  ne pas afficher\n-->\n\n## 31.02 — 15 janvier 2027\n\nVos logiciels passent\nà leurs dernières versions.\n\n- Firefox 146 → 147\n- **Steam** 1.0\n\nFin.\n\n## 31.01 — 1er janvier 2027\n\nBonne année !\n\n## 0.31.54 — passerelle\n";

    #[test]
    fn lit_les_sections() {
        let s = lire(EXEMPLE);
        assert_eq!(s.len(), 3);
        assert_eq!(s[0].version.to_string(), "31.02");
        assert_eq!(s[0].date, "15 janvier 2027");
        assert_eq!(
            s[0].blocs,
            vec![
                Bloc::Paragraphe("Vos logiciels passent à leurs dernières versions.".into()),
                Bloc::Puce("Firefox 146 → 147".into()),
                Bloc::Puce("**Steam** 1.0".into()),
                Bloc::Paragraphe("Fin.".into()),
            ]
        );
        assert_eq!(s[1].blocs, vec![Bloc::Paragraphe("Bonne année !".into())]);
    }

    #[test]
    fn choisit_les_bonnes_versions() {
        let s = lire(EXEMPLE);
        let v = |x: &str| Version::parse(x).unwrap();
        let choix = entre(&s, v("0.31.53"), v("31.02"));
        let noms: Vec<String> = choix.iter().map(|c| c.version.to_string()).collect();
        assert_eq!(noms, vec!["31.02", "31.01", "0.31.54"]);
        assert_eq!(entre(&s, v("31.01"), v("31.02")).len(), 1);
        assert!(entre(&s, v("31.02"), v("31.02")).is_empty());
    }

    #[test]
    fn gras() {
        assert_eq!(morceaux("a **b** c"), vec![("a ".into(), false), ("b".into(), true), (" c".into(), false)]);
        assert_eq!(morceaux("**x**"), vec![("x".into(), true)]);
    }
}
