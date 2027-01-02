use auphen_core::*;

const SCREEN: Screen = Screen { frame: Rect::new(0.0, 0.0, 1920.0, 1080.0) };
const STEP: f64 = 1.0 / 30.0;

fn button(title: &str, x: f64, y: f64) -> Target {
    Target::new(Role::Button, title, Rect::new(x - 14.0, y - 14.0, 28.0, 28.0))
}

fn toolbar() -> Vec<Target> {
    (0..26).map(|i| button(&format!("Tool {i}"), 40.0 + 40.0 * i as f64, 56.0)).collect()
}

/// Runs the engine with a shaky hand resting at `hand`. Returns the clicks as (index, time).
fn hold(engine: &mut Engine, targets: &[Target], hand: Point, tremor: f64, clock: &mut f64, seconds: f64) -> Vec<(usize, f64)> {
    let end = *clock + seconds;
    let mut clicks = Vec::new();
    while *clock < end {
        *clock += STEP;
        let phase = std::f64::consts::TAU * 5.5 * *clock;
        let pointer = Point::new(hand.x + tremor * phase.sin(), hand.y + 0.4 * tremor * phase.cos());
        if let Some(index) = engine.update(pointer, targets, *clock).activate {
            clicks.push((index, *clock));
            engine.activated(pointer, *clock);
        }
    }
    clicks
}

fn opened(config: Config) -> Engine {
    let mut engine = Engine::new(config);
    engine.open(SCREEN, SCREEN.origin());
    engine
}

#[test]
fn aiming_from_the_dial_selects_by_direction() {
    let targets = [button("Left", 200.0, 540.0), button("Right", 1700.0, 540.0), button("Up", 960.0, 60.0)];
    for (dx, dy, expected) in [(-60.0, 0.0, 0), (60.0, 0.0, 1), (0.0, -60.0, 2)] {
        let mut engine = opened(Config::default());
        let mut clock = 0.0;
        let clicks = hold(&mut engine, &targets, Point::new(960.0 + dx, 540.0 + dy), 0.0, &mut clock, 3.0);
        assert_eq!(clicks.first().map(|c| c.0), Some(expected));
    }
}

#[test]
fn locks_then_clicks_on_the_timer() {
    let targets = [button("Left", 200.0, 540.0)];
    let mut engine = opened(Config { mobility: 0, jerk: 0, ..Config::default() });
    let mut clock = 0.0;
    let clicks = hold(&mut engine, &targets, Point::new(900.0, 540.0), 0.0, &mut clock, 2.0);
    assert!((clicks[0].1 - 1.15).abs() < 0.12, "clicked at {}", clicks[0].1);
}

#[test]
fn strong_tremor_still_reaches_every_button_in_a_crowded_toolbar() {
    let targets = toolbar();
    for (index, target) in targets.iter().enumerate() {
        let mut engine = opened(Config { mobility: 3, jerk: 3, ..Config::default() });
        let mut clock = 0.0;
        let clicks = hold(&mut engine, &targets, target.frame.center(), 14.0, &mut clock, 8.0);
        assert_eq!(clicks.first().map(|c| c.0), Some(index));
    }
}

#[test]
fn resting_never_clicks_twice() {
    let targets = toolbar();
    for (jerk, tremor) in [(0, 0.0), (1, 3.0), (2, 8.0), (3, 16.0)] {
        let mut engine = opened(Config { mobility: 1, jerk, ..Config::default() });
        let mut clock = 0.0;
        let clicks = hold(&mut engine, &targets, targets[5].frame.center(), tremor, &mut clock, 30.0);
        assert_eq!(clicks.len(), 1, "jerk {jerk}");
    }
}

#[test]
fn opening_never_clicks_until_the_pointer_moves() {
    let targets = toolbar();
    let mut engine = Engine::new(Config::default());
    let rest = targets[3].frame.center();
    engine.open(SCREEN, rest);
    let mut clock = 0.0;
    assert!(hold(&mut engine, &targets, rest, 1.0, &mut clock, 10.0).is_empty());
}

#[test]
fn risky_buttons_need_a_second_choice() {
    let at = |dx: f64| Point::new(960.0 + dx, 540.0);
    for title in ["Delete", "Eliminar", "Supprimer", "Löschen", "Konto löschen", "Excluir"] {
        let targets = [button(title, 200.0, 540.0), button("Save", 1700.0, 540.0)];
        let mut engine = opened(Config::default());
        let mut clock = 0.0;
        assert!(hold(&mut engine, &targets, at(-60.0), 0.0, &mut clock, 6.0).is_empty(), "first choice only asks for {title}");
        assert!(hold(&mut engine, &targets, at(0.0), 0.0, &mut clock, 0.5).is_empty());
        let clicks = hold(&mut engine, &targets, at(-60.0), 0.0, &mut clock, 3.0);
        assert_eq!(clicks.first().map(|c| c.0), Some(0), "{title}");
    }

    let targets = [button("Delete", 200.0, 540.0), button("Save", 1700.0, 540.0)];
    let mut trusting = opened(Config { confirm_risky: false, ..Config::default() });
    let mut clock = 0.0;
    assert_eq!(hold(&mut trusting, &targets, at(-60.0), 0.0, &mut clock, 3.0).len(), 1);
}

#[test]
fn tremor_is_detected_and_adds_help() {
    let targets = toolbar();
    let mut engine = opened(Config::default());
    let mut clock = 0.0;
    let before = engine.tuning();
    hold(&mut engine, &targets, Point::new(500.0, 700.0), 16.0, &mut clock, 5.0);
    assert!(engine.tuning().click_delay > before.click_delay);
    assert_eq!(engine.tuning(), Tuning::new(1, 3));
}

#[test]
fn a_physical_click_takes_the_button_under_the_pointer() {
    let targets = toolbar();
    for (index, target) in targets.iter().enumerate() {
        let mut engine = opened(Config::default());
        assert_eq!(engine.click(target.frame.center(), &targets, 1.0), Some(index));
    }
}

#[test]
fn snapping_keeps_the_current_target_and_prefers_nested_ones() {
    let pair = [button("Bold", 114.0, 114.0), button("Italic", 154.0, 114.0)];
    assert_eq!(pick_pointed(&pair, Point::new(138.0, 114.0), Some(0)), Some(0));
    assert_eq!(pick_pointed(&pair, Point::new(150.0, 114.0), Some(0)), Some(1));
    assert_eq!(pick_pointed(&pair, Point::new(400.0, 400.0), None), None);

    let nested = [
        Target::new(Role::Row, "Row", Rect::new(50.0, 90.0, 400.0, 50.0)),
        Target::new(Role::Link, "Link", Rect::new(100.0, 100.0, 80.0, 28.0)),
    ];
    assert_eq!(pick_pointed(&nested, Point::new(120.0, 110.0), Some(0)), Some(1));
}

#[test]
fn risky_words() {
    for title in [
        "Delete", "Send", "Move to Trash", "Don\u{2019}t Save", "Empty Trash\u{2026}", "Place order", "Eliminar", "Borrar",
        "Supprimer", "Löschen", "Excluir", "Enviar", "Envoyer", "Senden", "Cerrar sesión", "Se déconnecter", "Abmelden",
        "Sair", "Pagar", "Payer", "Bezahlen", "Comprar", "Acheter", "Kaufen", "Confirmar pedido", "Passer commande",
        "Bestellen",
        "Nachricht senden", "Konto löschen", "Jetzt kaufen", "Zahlungspflichtig bestellen", "Neu starten",
        "Nicht sichern", "Änderungen verwerfen", "Sí, eliminar", "Tout supprimer", "Salvar e enviar",
        "Mover para o Lixo", "Vaciar la papelera",
        "Quitar marcador", "Suprimir", "Cerrar la sesión", "Enlever", "Abandonner les modifications", "Neustart",
        "Gruppe verlassen", "Abschicken", "Repor", "Submeter", "Esvaziar o Lixo",
    ] {
        assert!(is_risky(title), "{title}");
    }
    for title in [
        "Save", "Trash", "Close", "", "Sender details", "Send troops to the border, minister says", "Cerrar", "Confirmar",
        "Se", "Bestellungen", "Enviado", "Suppression", "Eliminar no es una opción, dice el ministro",
        "Supprimer n'est pas une solution selon le ministre", "Löschen ist keine Option für das Ministerium",
        "Excluir agora não é política do governo, diz ministro",
        "File format", "Blog post", "Password reset", "Nachrichten", "Papierkorb", "Gesendet",
        "Vollbild ein-/ausschalten", "Abbrechen", "Annuler", "Guardar", "Enregistrer",
    ] {
        assert!(!is_risky(title), "{title}");
    }
}

#[test]
fn only_a_lone_quick_tap_opens_the_overlay() {
    let mut tap = TapDetector::default();
    tap.pressed(0.0);
    assert!(tap.released(0.2));
    tap.pressed(1.0);
    tap.other_input();
    tap.pressed(1.1);
    assert!(!tap.released(1.2), "Ctrl+C");
    tap.pressed(2.0);
    assert!(!tap.released(4.0), "long hold");
}
