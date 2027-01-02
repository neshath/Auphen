package app.auphen.core;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.ArrayList;
import java.util.List;
import org.junit.Test;

public class EngineTest {
    private static final Rect SCREEN = new Rect(0, 0, 412, 915);
    private static final Point DIAL = SCREEN.center();
    private double clock;

    private static Target button(String title, double x, double y) {
        return new Target(Role.BUTTON, title, new Rect(x - 24, y - 24, 48, 48));
    }

    private static List<Target> keypad() {
        List<Target> targets = new ArrayList<>();
        for (int row = 0; row < 4; row++) {
            for (int column = 0; column < 5; column++) {
                targets.add(button("Key " + (row * 5 + column), 60 + 72 * column, 90 + 64 * row));
            }
        }
        return targets;
    }

    private static Engine opened(int mobility, int shake) {
        Engine engine = new Engine(new Engine.Config(mobility, shake, true, true, 24));
        engine.open(SCREEN, DIAL);
        return engine;
    }

    private List<Integer> hold(Engine engine, List<Target> targets, Point hand, double tremor, double seconds) {
        List<Integer> clicks = new ArrayList<>();
        for (double end = clock + seconds; clock < end; ) {
            clock += 1 / 30.0;
            double phase = 2 * Math.PI * 5.5 * clock;
            Point pointer = new Point(hand.x() + tremor * Math.sin(phase), hand.y() + 0.4 * tremor * Math.cos(phase));
            int activate = engine.update(pointer, targets, clock).activate();
            if (activate >= 0) {
                clicks.add(activate);
                engine.activated(pointer, clock);
            }
        }
        return clicks;
    }

    @Test
    public void aimingFromTheDialSelectsByDirection() {
        List<Target> targets = List.of(button("Up", 206, 60), button("Down", 206, 850), button("Left", 30, 457));
        double[][] aims = {{0, -50}, {0, 50}, {-50, 0}};
        for (int i = 0; i < aims.length; i++) {
            Point hand = new Point(DIAL.x() + aims[i][0], DIAL.y() + aims[i][1]);
            assertEquals(List.of(i), hold(opened(1, 1), targets, hand, 0, 3));
        }
    }

    @Test
    public void strongTremorStillReachesEveryButton() {
        List<Target> targets = keypad();
        for (int i = 0; i < targets.size(); i++) {
            List<Integer> clicks = hold(opened(3, 3), targets, targets.get(i).frame().center(), 14, 8);
            assertEquals(List.of(i), clicks);
        }
    }

    @Test
    public void restingOrOpeningNeverClicksAgain() {
        List<Target> targets = keypad();
        Point rest = targets.get(7).frame().center();
        for (int shake = 0; shake < 4; shake++) {
            assertEquals(1, hold(opened(1, shake), targets, rest, new double[]{0, 3, 8, 16}[shake], 30).size());
        }
        Engine engine = new Engine(Engine.Config.DEFAULT);
        engine.open(SCREEN, rest);
        assertTrue(hold(engine, targets, rest, 1, 10).isEmpty());
    }

    @Test
    public void riskyButtonsNeedASecondChoice() {
        Point aim = new Point(DIAL.x(), DIAL.y() - 50);
        for (String title : new String[]{"Delete", "Eliminar", "Supprimer", "Löschen", "Konto löschen", "Excluir"}) {
            clock = 0;
            List<Target> targets = List.of(button(title, 206, 60), button("Keep", 206, 850));
            Engine engine = opened(1, 1);
            assertTrue(title, hold(engine, targets, aim, 0, 6).isEmpty());
            engine.lifted();
            assertTrue(title, hold(engine, targets, DIAL, 0, 0.5).isEmpty());
            assertEquals(title, List.of(0), hold(engine, targets, aim, 0, 3));
        }
    }

    @Test
    public void tremorIsDetectedAndAddsHelp() {
        Engine engine = opened(1, 1);
        hold(engine, keypad(), new Point(200, 700), 16, 5);
        assertEquals(Tuning.of(1, 3), engine.tuning());
    }

    @Test
    public void mouseClickTakesTheButtonUnderIt() {
        List<Target> targets = keypad();
        for (int i = 0; i < targets.size(); i++) {
            assertEquals(i, opened(1, 1).click(targets.get(i).frame().center(), targets, 1));
        }
    }

    @Test
    public void riskyWords() {
        for (String title : new String[]{
            "Delete", "Send", "Move to Trash", "Don\u2019t Save", "Place order", "Eliminar", "Borrar", "Supprimer",
            "Löschen", "LÖSCHEN", "Excluir", "Enviar", "Envoyer", "Senden", "Cerrar sesión", "Se déconnecter",
            "Abmelden", "Sair", "Pagar", "Payer", "Bezahlen", "Comprar", "Acheter", "Kaufen", "Confirmar pedido",
            "Passer commande", "Bestellen",
            "Nachricht senden", "Konto löschen", "Jetzt kaufen", "Zahlungspflichtig bestellen", "Neu starten",
            "Nicht sichern", "Änderungen verwerfen", "Sí, eliminar", "Tout supprimer", "Salvar e enviar",
            "Mover para o Lixo", "Vaciar la papelera",
            "Quitar marcador", "Suprimir", "Cerrar la sesión", "Enlever", "Abandonner les modifications", "Neustart",
            "Gruppe verlassen", "Abschicken", "Repor", "Submeter", "Esvaziar o Lixo"
        }) {
            assertTrue(title, Safety.isRisky(title));
        }
        for (String title : new String[]{
            "Save", "Trash", "", "Sender details", "Send troops to the border, minister says", "Cerrar", "Confirmar",
            "Se", "Bestellungen", "Enviado", "Suppression", "Eliminar no es una opción, dice el ministro",
            "Supprimer n'est pas une solution selon le ministre", "Löschen ist keine Option für das Ministerium",
            "Excluir agora não é política do governo, diz ministro",
            "File format", "Blog post", "Password reset", "Nachrichten", "Papierkorb", "Gesendet",
            "Vollbild ein-/ausschalten", "Abbrechen", "Annuler", "Guardar", "Enregistrer"
        }) {
            assertFalse(title, Safety.isRisky(title));
        }
    }
}
