package app.auphen.core;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Set;

public final class Safety {
    /** English words only count at the start. Many are also nouns, as in "File format" or "Blog post". */
    private static final Set<String> FIRST_WORDS = Set.of(
            "delete", "remove", "erase", "discard", "send", "submit", "pay", "buy", "purchase", "transfer", "publish",
            "post", "uninstall", "format", "reset", "restart", "quit", "overwrite", "replace", "unsubscribe");
    /**
     * Spanish, French, German and Portuguese words count at the start or the end. German puts the verb
     * last, as in "Nachricht senden", and so do answers such as "Sí, eliminar".
     */
    private static final Set<String> FIRST_OR_LAST_WORDS = Set.of(
            "eliminar", "borrar", "supprimer", "löschen", "excluir", "apagar", "entfernen", "remover", "effacer",
            "descartar", "enviar", "envoyer", "senden", "soumettre", "absenden", "pagar", "payer", "bezahlen",
            "comprar", "acheter", "kaufen", "transferir", "transférer", "überweisen", "publicar", "publier",
            "veröffentlichen", "desinstalar", "désinstaller", "deinstallieren", "formatear", "formater", "formatieren",
            "formatar", "restablecer", "réinitialiser", "zurücksetzen", "redefinir", "reiniciar", "redémarrer",
            "neustarten", "salir", "quitter", "beenden", "sair", "sobrescribir", "écraser", "überschreiben",
            "sobrescrever", "reemplazar", "remplacer", "ersetzen", "substituir", "desuscribirse", "abbestellen",
            "abmelden", "déconnexion", "éteindre", "herunterfahren", "desligar", "bestellen", "verwerfen", "commander",
            "quitar", "suprimir", "sustituir", "retirar", "enlever", "abandonner", "retirer", "recommencer", "neustart",
            "verlassen", "abschicken", "versenden", "verschicken", "repor", "submeter", "deletar", "reinicializar",
            "resetar", "recomeçar");
    private static final List<String> PHRASES = List.of(
            "move to trash", "empty trash", "move to bin", "empty bin", "sign out", "log out", "shut down",
            "don't save", "place order", "clear all", "mover a la papelera", "vaciar papelera", "cerrar sesión",
            "no guardar", "confirmar pedido", "cancelar suscripción", "mettre à la corbeille", "vider la corbeille",
            "se déconnecter", "ne pas enregistrer", "passer commande", "se désabonner", "in den papierkorb",
            "papierkorb leeren", "nicht speichern", "mover para a lixeira", "esvaziar lixeira", "encerrar sessão",
            "não salvar", "não guardar", "fazer pedido", "cancelar inscrição", "tout effacer", "alles löschen",
            "limpar tudo", "neu starten", "nicht sichern", "vaciar la papelera", "esvaziar a lixeira",
            "mover para o lixo", "esvaziar lixo", "trasladar a la papelera", "placer dans la corbeille",
            "fermer la session", "terminar sessão", "finalizar sessão", "realizar pedido", "hacer pedido",
            "finalizar compra", "darse de baja", "cerrar la sesión", "esvaziar o lixo", "terminar a sessão",
            "mover para lixeira", "limpar lixeira", "limpiar todo", "alles leeren", "alle leeren");

    private Safety() {
    }

    /** Whether a button is hard to undo. Only short titles count, so a headline is not treated as a button. */
    public static boolean isRisky(String title) {
        List<String> words = new ArrayList<>();
        for (String word : title.toLowerCase(Locale.ROOT).replace('\u2019', '\'').split("[^\\p{L}']+")) {
            if (!word.isEmpty()) {
                words.add(word);
            }
        }
        if (words.isEmpty() || words.size() > 4) {
            return false;
        }
        String sentence = String.join(" ", words);
        return FIRST_WORDS.contains(words.get(0))
                || FIRST_OR_LAST_WORDS.contains(words.get(0))
                || FIRST_OR_LAST_WORDS.contains(words.get(words.size() - 1))
                || PHRASES.stream().anyMatch(sentence::contains);
    }

    /** Asks for a risky button to be chosen twice, using the same gesture as any other click. */
    static final class Confirmation {
        private static final double WINDOW = 10, MINIMUM_INTERVAL = 0.6;
        private String pending;
        private double since;

        boolean isWaiting() {
            return pending != null;
        }

        void expire(double now) {
            if (pending != null && now - since > WINDOW) {
                pending = null;
            }
        }

        void reset() {
            pending = null;
        }

        boolean shouldActivate(String title, double now) {
            if (!isRisky(title)) {
                pending = null;
                return true;
            }
            if (title.equals(pending) && now - since <= WINDOW) {
                // A shaky double press must not count as the confirmation.
                if (now - since < MINIMUM_INTERVAL) {
                    return false;
                }
                pending = null;
                return true;
            }
            pending = title;
            since = now;
            return false;
        }
    }

    /** Estimates how shaky the pointer is while the hand holds a position. */
    static final class Tremor {
        private static final double SPAN = 1.2, HALF_WINDOW = 0.125;
        private final List<double[]> samples = new ArrayList<>();
        private double amplitude;

        int level() {
            return amplitude < 1.5 ? 0 : amplitude < 5 ? 1 : amplitude < 11 ? 2 : 3;
        }

        /** Forgets recent movement, for example when the finger is lifted, but keeps the estimate. */
        void pause() {
            samples.clear();
        }

        void process(Point position, double now) {
            if (!samples.isEmpty() && now <= samples.get(samples.size() - 1)[0]) {
                return;
            }
            samples.add(new double[]{now, position.x(), position.y()});
            samples.removeIf(sample -> now - sample[0] > SPAN);
            double first = samples.get(0)[0];
            if (now - first < SPAN * 0.8 || samples.size() < 16) {
                return;
            }
            // Remove the slow, intended movement and measure what is left.
            Point start = null;
            double residual = 0, travel = 0;
            int count = 0;
            for (double[] sample : samples) {
                if (sample[0] - first < HALF_WINDOW || now - sample[0] < HALF_WINDOW) {
                    continue;
                }
                double x = 0, y = 0;
                int near = 0;
                for (double[] other : samples) {
                    if (Math.abs(other[0] - sample[0]) <= HALF_WINDOW) {
                        x += other[1];
                        y += other[2];
                        near++;
                    }
                }
                Point mean = new Point(x / near, y / near);
                if (start == null) {
                    start = mean;
                }
                travel = Math.max(travel, start.distance(mean));
                residual += Math.pow(mean.distance(new Point(sample[1], sample[2])), 2);
                count++;
            }
            double measured = count == 0 ? 0 : Math.sqrt(2 * residual / count);
            // Fast aiming movements are not tremor. Only learn while the hand is roughly still.
            if (count > 0 && travel < 10 + measured * 2) {
                amplitude += (measured - amplitude) * 0.08;
            }
        }
    }
}
