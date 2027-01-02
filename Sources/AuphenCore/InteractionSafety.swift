import Foundation
import CoreGraphics

/// Recognises buttons that are hard to undo, such as Delete or Send.
public enum RiskyActionClassifier {
    /// English words only count at the start. Many are also nouns, as in "File format" or "Blog post".
    private static let leadingWords: Set<String> = [
        "delete", "remove", "erase", "discard", "send", "submit", "pay", "buy", "purchase", "transfer", "publish",
        "post", "uninstall", "format", "reset", "restart", "quit", "overwrite", "replace", "unsubscribe"
    ]
    /// Spanish, French, German and Portuguese words count at the start or the end. German puts the verb
    /// last, as in "Nachricht senden", and so do answers such as "Sí, eliminar".
    private static let leadingOrTrailingWords: Set<String> = [
        "eliminar", "borrar", "supprimer", "löschen", "excluir", "apagar", "entfernen", "remover", "effacer",
        "descartar", "enviar", "envoyer", "senden", "soumettre", "absenden", "pagar", "payer", "bezahlen", "comprar",
        "acheter", "kaufen", "transferir", "transférer", "überweisen", "publicar", "publier", "veröffentlichen",
        "desinstalar", "désinstaller", "deinstallieren", "formatear", "formater", "formatieren", "formatar",
        "restablecer", "réinitialiser", "zurücksetzen", "redefinir", "reiniciar", "redémarrer", "neustarten", "salir",
        "quitter", "beenden", "sair", "sobrescribir", "écraser", "überschreiben", "sobrescrever", "reemplazar",
        "remplacer", "ersetzen", "substituir", "desuscribirse", "abbestellen", "abmelden", "déconnexion", "éteindre",
        "herunterfahren", "desligar", "bestellen", "verwerfen", "commander", "quitar", "suprimir", "sustituir",
        "retirar", "enlever", "abandonner", "retirer", "recommencer", "neustart", "verlassen", "abschicken",
        "versenden", "verschicken", "repor", "submeter", "deletar", "reinicializar", "resetar", "recomeçar"
    ]
    private static let phrases = [
        "move to trash", "empty trash", "move to bin", "empty bin", "sign out", "log out", "shut down", "don't save",
        "place order", "clear all", "mover a la papelera", "vaciar papelera", "cerrar sesión", "no guardar",
        "confirmar pedido", "cancelar suscripción", "mettre à la corbeille", "vider la corbeille", "se déconnecter",
        "ne pas enregistrer", "passer commande", "se désabonner", "in den papierkorb", "papierkorb leeren",
        "nicht speichern", "mover para a lixeira", "esvaziar lixeira", "encerrar sessão", "não salvar", "não guardar",
        "fazer pedido", "cancelar inscrição", "tout effacer", "alles löschen", "limpar tudo", "neu starten",
        "nicht sichern", "vaciar la papelera", "esvaziar a lixeira", "mover para o lixo", "esvaziar lixo",
        "trasladar a la papelera", "placer dans la corbeille", "fermer la session", "terminar sessão",
        "finalizar sessão", "realizar pedido", "hacer pedido", "finalizar compra", "darse de baja", "cerrar la sesión",
        "esvaziar o lixo", "terminar a sessão", "mover para lixeira", "limpar lixeira", "limpiar todo", "alles leeren",
        "alle leeren"
    ]

    /// Only short titles count, so a news headline that starts with "Send" is not treated as a button.
    public static func isRisky(title: String?) -> Bool {
        guard let title else { return false }
        let normalized = title.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let words = normalized.split { !($0.isLetter || $0 == "'") }.map(String.init)
        guard let first = words.first, let last = words.last, words.count <= 4 else { return false }
        if leadingWords.contains(first) { return true }
        if leadingOrTrailingWords.contains(first) || leadingOrTrailingWords.contains(last) { return true }
        let sentence = words.joined(separator: " ")
        return phrases.contains { sentence.contains($0) }
    }
}

/// Asks for a risky button to be chosen twice: aim and lock, move away, then come back.
/// The gesture is the same as any other click, so it also works hands-free.
public struct ActionConfirmationGate: Sendable {
    public var window: TimeInterval
    public var minimumInterval: TimeInterval
    private var pending: (key: String, time: TimeInterval)?

    public init(window: TimeInterval = 10, minimumInterval: TimeInterval = 0.6) {
        self.window = window
        self.minimumInterval = minimumInterval
    }

    public var isWaitingForConfirmation: Bool { pending != nil }

    public mutating func shouldActivate(key: String, title: String?, at time: TimeInterval) -> Bool {
        guard RiskyActionClassifier.isRisky(title: title) else {
            pending = nil
            return true
        }

        if let pending, pending.key == key, time - pending.time <= window {
            // A shaky double press must not count as the confirmation.
            guard time - pending.time >= minimumInterval else { return false }
            self.pending = nil
            return true
        }

        pending = (key, time)
        return false
    }

    public mutating func expire(at time: TimeInterval) {
        if let pending, time - pending.time > window {
            self.pending = nil
        }
    }

    public mutating func reset() {
        pending = nil
    }
}

/// Detects a modifier key tapped on its own, so shortcuts such as Control-C do not open the overlay.
public struct ModifierTapDetector: Sendable {
    public var maximumHold: TimeInterval
    private var pressedAt: TimeInterval?

    public init(maximumHold: TimeInterval = 0.6) {
        self.maximumHold = maximumHold
    }

    /// Returns true when the modifier was pressed and released quickly with nothing in between.
    public mutating func modifiersChanged(isDown: Bool, hasOtherModifiers: Bool, at time: TimeInterval) -> Bool {
        if isDown {
            pressedAt = hasOtherModifiers ? nil : (pressedAt ?? time)
            return false
        }
        defer { pressedAt = nil }
        guard let pressedAt else { return false }
        return time - pressedAt <= maximumHold
    }

    public mutating func otherInput() {
        pressedAt = nil
    }
}

/// Estimates how shaky the pointer is while the hand is holding a position.
public struct TremorEstimator: Sendable {
    public private(set) var amplitude: Double = 0
    private var samples: [(time: TimeInterval, point: CGPoint)] = []
    private let span: TimeInterval = 1.2
    private let smoothingSpan: TimeInterval = 0.25

    public init() {}

    public var jerkClass: JerkClass {
        switch amplitude {
        case ..<1.5: return .j0
        case ..<5: return .j1
        case ..<11: return .j2
        default: return .j3
        }
    }

    public mutating func process(position: CGPoint, timestamp: TimeInterval) {
        if let last = samples.last, timestamp <= last.time { return }
        samples.append((timestamp, position))
        samples.removeAll { timestamp - $0.time > span }
        guard let first = samples.first, timestamp - first.time >= span * 0.8, samples.count >= 16 else { return }

        // Remove the slow, intended movement and measure what is left.
        var smooth: [CGPoint] = []
        var residual = 0.0
        for sample in samples where sample.time - first.time >= smoothingSpan / 2 && timestamp - sample.time >= smoothingSpan / 2 {
            let nearby = samples.filter { abs($0.time - sample.time) <= smoothingSpan / 2 }
            let count = CGFloat(nearby.count)
            let mean = CGPoint(
                x: nearby.reduce(0) { $0 + $1.point.x } / count,
                y: nearby.reduce(0) { $0 + $1.point.y } / count
            )
            smooth.append(mean)
            residual += pow(sample.point.x - mean.x, 2) + pow(sample.point.y - mean.y, 2)
        }
        guard let start = smooth.first, let end = smooth.last else { return }
        let measured = (2 * residual / Double(smooth.count)).squareRoot()
        let travel = smooth.map { hypot($0.x - start.x, $0.y - start.y) }.max() ?? 0

        // Fast aiming movements are not tremor. Only learn while the hand is roughly still.
        guard max(travel, hypot(end.x - start.x, end.y - start.y)) < 10 + measured * 2 else { return }
        amplitude += (measured - amplitude) * 0.08
    }
}

public extension JerkClass {
    /// The stronger of two levels, so automatic detection never reduces the help a person has chosen.
    static func stronger(_ lhs: JerkClass, _ rhs: JerkClass) -> JerkClass {
        let order = JerkClass.allCases
        return (order.firstIndex(of: lhs) ?? 0) >= (order.firstIndex(of: rhs) ?? 0) ? lhs : rhs
    }
}
