use crate::Point;

/// English words only count at the start. Many are also nouns, as in "File format" or "Blog post".
const RISKY_FIRST_WORDS: [&str; 20] = [
    "delete", "remove", "erase", "discard", "send", "submit", "pay", "buy", "purchase", "transfer", "publish", "post",
    "uninstall", "format", "reset", "restart", "quit", "overwrite", "replace", "unsubscribe",
];
/// Spanish, French, German and Portuguese words count at the start or the end. German puts the verb
/// last, as in "Nachricht senden", and so do answers such as "Sí, eliminar".
const RISKY_FIRST_OR_LAST_WORDS: [&str; 82] = [
    "eliminar", "borrar", "supprimer", "löschen", "excluir", "apagar", "entfernen", "remover", "effacer", "descartar",
    "enviar", "envoyer", "senden", "soumettre", "absenden", "pagar", "payer", "bezahlen", "comprar", "acheter",
    "kaufen", "transferir", "transférer", "überweisen", "publicar", "publier", "veröffentlichen", "desinstalar",
    "désinstaller", "deinstallieren", "formatear", "formater", "formatieren", "formatar", "restablecer",
    "réinitialiser", "zurücksetzen", "redefinir", "reiniciar", "redémarrer", "neustarten", "salir", "quitter",
    "beenden", "sair", "sobrescribir", "écraser", "überschreiben", "sobrescrever", "reemplazar", "remplacer",
    "ersetzen", "substituir", "desuscribirse", "abbestellen", "abmelden", "déconnexion", "éteindre", "herunterfahren",
    "desligar", "bestellen", "verwerfen", "commander", "quitar", "suprimir", "sustituir", "retirar", "enlever",
    "abandonner", "retirer", "recommencer", "neustart", "verlassen", "abschicken", "versenden", "verschicken", "repor",
    "submeter", "deletar", "reinicializar", "resetar", "recomeçar",
];
const RISKY_PHRASES: [&str; 58] = [
    "move to trash", "empty trash", "move to bin", "empty bin", "sign out", "log out", "shut down", "don't save",
    "place order", "clear all", "mover a la papelera", "vaciar papelera", "cerrar sesión", "no guardar",
    "confirmar pedido", "cancelar suscripción", "mettre à la corbeille", "vider la corbeille", "se déconnecter",
    "ne pas enregistrer", "passer commande", "se désabonner", "in den papierkorb", "papierkorb leeren",
    "nicht speichern", "mover para a lixeira", "esvaziar lixeira", "encerrar sessão", "não salvar", "não guardar",
    "fazer pedido", "cancelar inscrição", "tout effacer", "alles löschen", "limpar tudo", "neu starten",
    "nicht sichern", "vaciar la papelera", "esvaziar a lixeira", "mover para o lixo", "esvaziar lixo",
    "trasladar a la papelera", "placer dans la corbeille", "fermer la session", "terminar sessão", "finalizar sessão",
    "realizar pedido", "hacer pedido", "finalizar compra", "darse de baja", "cerrar la sesión", "esvaziar o lixo",
    "terminar a sessão", "mover para lixeira", "limpar lixeira", "limpiar todo", "alles leeren", "alle leeren",
];

/// Whether a button is hard to undo. Only short titles count, so a headline is not treated as a button.
pub fn is_risky(title: &str) -> bool {
    let normalized = title.to_lowercase().replace('\u{2019}', "'");
    let words: Vec<&str> = normalized.split(|c: char| !(c.is_alphabetic() || c == '\'')).filter(|w| !w.is_empty()).collect();
    match (words.first(), words.last()) {
        (Some(first), Some(last)) if words.len() <= 4 => {
            let sentence = words.join(" ");
            RISKY_FIRST_WORDS.contains(first)
                || [first, last].iter().any(|word| RISKY_FIRST_OR_LAST_WORDS.contains(word))
                || RISKY_PHRASES.iter().any(|phrase| sentence.contains(phrase))
        }
        _ => false,
    }
}

/// Blocks auto-click after an activation until the pointer has clearly moved.
#[derive(Clone, Copy, Debug, Default)]
pub struct RearmGate {
    anchor: Option<Point>,
}

impl RearmGate {
    pub fn hold(&mut self, at: Point) {
        self.anchor = Some(at);
    }
    pub fn release(&mut self) {
        self.anchor = None;
    }
    pub fn allows(&mut self, at: Point, distance: f64) -> bool {
        match self.anchor {
            Some(anchor) if anchor.distance(at) < distance => false,
            _ => {
                self.anchor = None;
                true
            }
        }
    }
}

/// Asks for a risky button to be chosen twice, using the same gesture as any other click.
#[derive(Clone, Debug, Default)]
pub struct ConfirmationGate {
    pending: Option<(String, f64)>,
}

impl ConfirmationGate {
    const WINDOW: f64 = 10.0;
    const MINIMUM_INTERVAL: f64 = 0.6;

    pub fn is_waiting(&self) -> bool {
        self.pending.is_some()
    }
    pub fn should_activate(&mut self, title: &str, now: f64) -> bool {
        if !is_risky(title) {
            self.pending = None;
            return true;
        }
        if let Some((pending, since)) = &self.pending {
            if pending == title && now - since <= Self::WINDOW {
                // A shaky double press must not count as the confirmation.
                if now - since < Self::MINIMUM_INTERVAL {
                    return false;
                }
                self.pending = None;
                return true;
            }
        }
        self.pending = Some((title.to_owned(), now));
        false
    }
    pub fn expire(&mut self, now: f64) {
        if self.pending.as_ref().is_some_and(|(_, since)| now - since > Self::WINDOW) {
            self.pending = None;
        }
    }
    pub fn reset(&mut self) {
        self.pending = None;
    }
}

/// Detects a modifier key tapped on its own, so shortcuts such as Ctrl+C do not open the overlay.
#[derive(Clone, Copy, Debug, Default)]
pub struct TapDetector {
    pressed_at: Option<f64>,
}

impl TapDetector {
    const MAXIMUM_HOLD: f64 = 0.6;

    pub fn pressed(&mut self, now: f64) {
        self.pressed_at.get_or_insert(now);
    }
    pub fn released(&mut self, now: f64) -> bool {
        self.pressed_at.take().is_some_and(|since| now - since <= Self::MAXIMUM_HOLD)
    }
    /// Any other key, click or scroll.
    pub fn other_input(&mut self) {
        // A far past press time spoils this hold until the key is released.
        if self.pressed_at.is_some() {
            self.pressed_at = Some(f64::NEG_INFINITY);
        }
    }
}

/// Estimates how shaky the pointer is while the hand holds a position.
#[derive(Clone, Debug, Default)]
pub struct TremorEstimator {
    amplitude: f64,
    samples: Vec<(f64, Point)>,
}

impl TremorEstimator {
    const SPAN: f64 = 1.2;
    const HALF_WINDOW: f64 = 0.125;

    pub fn level(&self) -> u8 {
        match self.amplitude {
            a if a < 1.5 => 0,
            a if a < 5.0 => 1,
            a if a < 11.0 => 2,
            _ => 3,
        }
    }

    pub fn process(&mut self, position: Point, now: f64) {
        if self.samples.last().is_some_and(|(time, _)| now <= *time) {
            return;
        }
        self.samples.push((now, position));
        self.samples.retain(|(time, _)| now - time <= Self::SPAN);
        let first = self.samples[0].0;
        if now - first < Self::SPAN * 0.8 || self.samples.len() < 16 {
            return;
        }
        // Remove the slow, intended movement and measure what is left.
        let mut start = None;
        let (mut residual, mut travel, mut count) = (0.0, 0.0_f64, 0.0);
        for (time, point) in &self.samples {
            if time - first < Self::HALF_WINDOW || now - time < Self::HALF_WINDOW {
                continue;
            }
            let (mut x, mut y, mut n) = (0.0, 0.0, 0.0);
            for (other, p) in &self.samples {
                if (other - time).abs() <= Self::HALF_WINDOW {
                    x += p.x;
                    y += p.y;
                    n += 1.0;
                }
            }
            let mean = Point::new(x / n, y / n);
            travel = travel.max(start.get_or_insert(mean).distance(mean));
            residual += point.distance(mean).powi(2);
            count += 1.0;
        }
        if count == 0.0 {
            return;
        }
        let measured = (2.0 * residual / count).sqrt();
        // Fast aiming movements are not tremor. Only learn while the hand is roughly still.
        if travel < 10.0 + measured * 2.0 {
            self.amplitude += (measured - self.amplitude) * 0.08;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::is_risky;

    #[test]
    fn short_titles_in_several_languages() {
        for title in [
            "Delete",
            "Send",
            "Eliminar",
            "Borrar",
            "Supprimer",
            "Löschen",
            "LÖSCHEN",
            "Excluir",
            "Apagar",
            "Enviar",
            "Envoyer",
            "Senden",
            "Cerrar sesión",
            "Se déconnecter",
            "Abmelden",
            "Sair",
            "Pagar",
            "Payer",
            "Bezahlen",
            "Comprar",
            "Acheter",
            "Kaufen",
            "Confirmar pedido",
            "Passer commande",
            "Bestellen",
            "Vaciar papelera",
            "Vider la corbeille",
            "Papierkorb leeren",
            "No guardar",
            "Ne pas enregistrer",
            "Nicht speichern",
            "Não salvar",
            "Éteindre",
        ] {
            assert!(is_risky(title), "{title}");
        }
    }

    #[test]
    fn headlines_and_safe_words_are_ignored() {
        for title in [
            "Save",
            "Close",
            "Cerrar",
            "Confirmar",
            "Se",
            "Bestellungen",
            "Enviado",
            "Suppression",
            "Sender details",
            "Send troops to the border, minister says",
            "Eliminar no es una opción, dice el ministro",
            "Supprimer n'est pas une solution selon le ministre",
            "Löschen ist keine Option für das Ministerium",
            "Excluir agora não é política do governo, diz ministro",
        ] {
            assert!(!is_risky(title), "{title}");
        }
    }
}
