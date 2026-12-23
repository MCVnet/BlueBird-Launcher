import SwiftUI

struct ProductFeature: Identifiable {
    let title: String
    let symbol: String
    let detail: String

    var id: String { title }

    init(_ title: String, _ symbol: String, _ detail: String) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
    }
}

extension Product {
    var category: String? {
        switch id {
        case Self.folderID: "Dateiverwaltung"
        case Self.syncID: "Synchronisierung"
        case Self.warbleID: "Sprache und Audio"
        default: nil
        }
    }

    var cardTint: Color {
        switch id {
        case Self.folderID: .blue
        case Self.syncID: .teal
        case Self.warbleID: .purple
        default: .accentColor
        }
    }

    var features: [ProductFeature] {
        switch id {
        case Self.folderID:
            [
                .init("Zwei Ordner nebeneinander", "rectangle.split.2x1", "Durchsuche zwei Orte gleichzeitig und verschiebe oder kopiere Dateien von einer Seite auf die andere."),
                .init("Netzwerk und Cloud", "network", "Öffne Server, Freigaben und Cloud-Speicher aus der Dateiansicht."),
                .init("Stapelweise umbenennen", "pencil.line", "Wende Namensregeln auf mehrere Dateien an und prüfe das Ergebnis in der Vorschau."),
                .init("Favoriten und Arbeitsbereiche", "star", "Öffne häufig genutzte Orte und gespeicherte Zusammenstellungen erneut.")
            ]
        case Self.syncID:
            [
                .init("Ein- und Zwei-Wege-Abgleich", "arrow.left.arrow.right", "Lege für jedes Ordnerpaar fest, in welche Richtung Änderungen übernommen werden."),
                .init("Vorschau und Konflikte", "list.bullet.rectangle", "Prüfe geplante Aktionen und entscheide, welche Dateiversion bei Konflikten erhalten bleibt."),
                .init("Zeitpläne und Ereignisse", "clock", "Starte Aufgaben nach Zeitplan, bei Dateiänderungen oder beim Verbinden eines Laufwerks."),
                .init("Verlauf und Wiederherstellung", "arrow.counterclockwise", "Sieh nach, welche Dateien geändert wurden, und hole gesicherte Versionen zurück.")
            ]
        case Self.warbleID:
            [
                .init("Diktat per Kurzbefehl", "mic", "Sprich in das Mikrofon und füge den erkannten Text in die aktive App ein."),
                .init("Besprechungen transkribieren", "person.2", "Zeichne mit Freigabe Mikrofon und Systemton auf und transkribiere die Aufnahme."),
                .init("Audiodateien transkribieren", "waveform", "Öffne vorhandene Audiodateien und wandle sie auf dem Mac in Text um."),
                .init("Lokale Modelle und Verlauf", "internaldrive", "Wähle passende Modelle und öffne gespeicherte Transkriptionen erneut.")
            ]
        default: []
        }
    }
}
