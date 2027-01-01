//! Numéros de version de PalinGoneOS.
//!
//! - Format actuel : « série.numéro », le numéro toujours sur deux chiffres (31.01, 31.02…).
//! - Ancien format : X.Y.Z (jusqu'à 0.31.53, plus l'étiquette passerelle 0.31.54).
//!
//! Toute version au format actuel est plus récente que n'importe quelle version de
//! l'ancien format : l'ordre des variantes de l'énumération s'en charge.

use std::fmt;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Version {
    Ancienne(u32, u32, u32),
    Nouvelle(u32, u32),
}

impl Version {
    /// Accepte « 31.01 », « v31.01 », « 0.31.54 ». Refuse le reste (« 31.1 », « 1.0-beta »…),
    /// comme le service de mise à jour et polkit.
    pub fn parse(s: &str) -> Option<Self> {
        let s = s.trim();
        let s = s.strip_prefix('v').unwrap_or(s);
        let parts: Vec<&str> = s.split('.').collect();
        let nombre = |p: &str| -> Option<u32> {
            if p.is_empty() || !p.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            p.parse().ok()
        };
        match parts.as_slice() {
            [serie, numero] if numero.len() == 2 => Some(Self::Nouvelle(nombre(serie)?, nombre(numero)?)),
            [a, b, c] => Some(Self::Ancienne(nombre(a)?, nombre(b)?, nombre(c)?)),
            _ => None,
        }
    }
}

impl fmt::Display for Version {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Nouvelle(serie, numero) => write!(f, "{serie}.{numero:02}"),
            Self::Ancienne(a, b, c) => write!(f, "{a}.{b}.{c}"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::Version;

    fn v(s: &str) -> Version {
        Version::parse(s).unwrap()
    }

    #[test]
    fn nouveau_format() {
        assert_eq!(v("31.01").to_string(), "31.01");
        assert_eq!(v("v31.10").to_string(), "31.10");
        assert!(v("31.10") > v("31.09"));
        assert!(v("32.01") > v("31.99"));
    }

    #[test]
    fn le_nouveau_format_passe_devant_l_ancien() {
        assert!(v("31.01") > v("0.31.54"));
        assert!(v("1.01") > v("99.99.99"));
        assert!(v("0.31.54") > v("0.31.53"));
        assert!(v("0.30.10") > v("0.9.0"));
    }

    #[test]
    fn refuse_le_reste() {
        for s in ["31.1", "31.001", "1.0-beta", "1.0.0.1", "abc", "", "v", "31.0a", "-1.01", "+31.01", "installateur"] {
            assert_eq!(Version::parse(s), None, "{s}");
        }
    }
}
