import XCTest
@testable import AuphenCore

final class InteractionSafetyTests: XCTestCase {
    func testRiskyActionsAreRecognisedInShortTitlesOnly() {
        for title in [
            "Delete", "Send", "Move to Trash", "Don\u{2019}t Save", "Empty Trash\u{2026}", "Place order", "Remove item",
            "Eliminar", "Borrar", "Supprimer", "Löschen", "LÖSCHEN", "Excluir", "Enviar", "Envoyer", "Senden",
            "Cerrar sesión", "Se déconnecter", "Abmelden", "Sair", "Pagar", "Payer", "Bezahlen", "Comprar", "Acheter",
            "Kaufen", "Confirmar pedido", "Passer commande", "Bestellen",
            "Nachricht senden", "Konto löschen", "Jetzt kaufen", "Zahlungspflichtig bestellen", "Neu starten",
            "Nicht sichern", "Änderungen verwerfen", "Sí, eliminar", "Tout supprimer", "Salvar e enviar",
            "Mover para o Lixo", "Vaciar la papelera",
            "Quitar marcador", "Suprimir", "Cerrar la sesión", "Enlever", "Abandonner les modifications", "Neustart",
            "Gruppe verlassen", "Abschicken", "Repor", "Submeter", "Esvaziar o Lixo"
        ] {
            XCTAssertTrue(RiskyActionClassifier.isRisky(title: title), title)
        }
        for title in [
            "Save", "Bold", "Trash", "Close", "Next", "Sender details", "Send troops to the border, minister says",
            "Cerrar", "Confirmar", "Se", "Bestellungen", "Enviado", "Suppression",
            "Eliminar no es una opción, dice el ministro", "Supprimer n'est pas une solution selon le ministre",
            "Löschen ist keine Option für das Ministerium", "Excluir agora não é política do governo, diz ministro",
            "File format", "Blog post", "Password reset", "Nachrichten", "Papierkorb", "Gesendet",
            "Vollbild ein-/ausschalten", "Abbrechen", "Annuler", "Guardar", "Enregistrer"
        ] {
            XCTAssertFalse(RiskyActionClassifier.isRisky(title: title), title)
        }
        XCTAssertFalse(RiskyActionClassifier.isRisky(title: nil))
    }

    func testRiskyActionNeedsSecondDeliberateChoice() {
        var gate = ActionConfirmationGate()
        XCTAssertTrue(gate.shouldActivate(key: "save", title: "Save", at: 0))

        for title in ["Delete", "Eliminar", "Supprimer", "Löschen", "Konto löschen", "Excluir"] {
            XCTAssertFalse(gate.shouldActivate(key: title, title: title, at: 1), title)
            XCTAssertFalse(gate.shouldActivate(key: title, title: title, at: 1.2), "a shaky double press is not a confirmation")
            XCTAssertTrue(gate.shouldActivate(key: title, title: title, at: 4), title)
            XCTAssertFalse(gate.isWaitingForConfirmation)
        }
    }

    func testConfirmationExpiresAndIsPerTarget() {
        var gate = ActionConfirmationGate(window: 10)
        XCTAssertFalse(gate.shouldActivate(key: "delete", title: "Delete", at: 0))
        XCTAssertFalse(gate.shouldActivate(key: "send", title: "Send", at: 3))
        XCTAssertFalse(gate.shouldActivate(key: "send", title: "Send", at: 20))
        gate.expire(at: 31)
        XCTAssertFalse(gate.isWaitingForConfirmation)
    }

    func testModifierTapIgnoresShortcutsAndLongHolds() {
        var detector = ModifierTapDetector()
        XCTAssertFalse(detector.modifiersChanged(isDown: true, hasOtherModifiers: false, at: 0))
        XCTAssertTrue(detector.modifiersChanged(isDown: false, hasOtherModifiers: false, at: 0.2))

        _ = detector.modifiersChanged(isDown: true, hasOtherModifiers: false, at: 1)
        detector.otherInput()
        XCTAssertFalse(detector.modifiersChanged(isDown: false, hasOtherModifiers: false, at: 1.2), "Control-C")

        _ = detector.modifiersChanged(isDown: true, hasOtherModifiers: false, at: 2)
        XCTAssertFalse(detector.modifiersChanged(isDown: false, hasOtherModifiers: false, at: 4), "long hold")

        _ = detector.modifiersChanged(isDown: true, hasOtherModifiers: true, at: 5)
        XCTAssertFalse(detector.modifiersChanged(isDown: false, hasOtherModifiers: false, at: 5.1), "Control-Shift")
    }

    func testTremorEstimatorMatchesShakeSize() {
        XCTAssertEqual(estimate(amplitude: 0), .j0)
        XCTAssertEqual(estimate(amplitude: 3), .j1)
        XCTAssertEqual(estimate(amplitude: 8), .j2)
        XCTAssertEqual(estimate(amplitude: 16), .j3)
    }

    func testTremorEstimatorIgnoresDeliberateMovement() {
        var estimator = TremorEstimator()
        for step in 0..<120 {
            let time = Double(step) / 30
            estimator.process(position: CGPoint(x: 400 * time, y: 200 * sin(time)), timestamp: time)
        }
        XCTAssertEqual(estimator.jerkClass, .j0)
    }

    func testAutomaticLevelNeverReducesChosenHelp() {
        XCTAssertEqual(JerkClass.stronger(.j2, .j0), .j2)
        XCTAssertEqual(JerkClass.stronger(.j1, .j3), .j3)
    }

    private func estimate(amplitude: Double) -> JerkClass {
        var estimator = TremorEstimator()
        for step in 0..<150 {
            let time = Double(step) / 30
            let phase = 2 * Double.pi * 5.5 * time
            estimator.process(
                position: CGPoint(x: 500 + amplitude * sin(phase), y: 400 + 0.4 * amplitude * cos(phase)),
                timestamp: time
            )
        }
        return estimator.jerkClass
    }
}
