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

    func cardTint(for scheme: ColorScheme) -> Color {
        let dark = scheme == .dark
        let hex: UInt32 = switch id {
        case Self.folderID: dark ? 0x83BAFF : 0x254E91
        case Self.syncID: dark ? 0x71D7C2 : 0x17675A
        case Self.warbleID: dark ? 0xD3A7F3 : 0x70418E
        case LauncherUpdate.bundleID: dark ? 0xE1AB76 : 0x915825
        default: dark ? 0x8EBEFF : 0x27558C
        }
        return Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
                     blue: Double(hex & 255) / 255)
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
        case LauncherUpdate.bundleID:
            [
                .init("Direktupdates", "arrow.down.circle", "Beziehe geprüfte Updates aus den offiziellen GitHub-Releases."),
                .init("Versionsauswahl", "list.bullet", "Lies Versionshinweise und wähle verfügbare Versionen der Tools."),
                .init("Deinstallation", "trash", "Prüfe vorab, welche App-Dateien in den Papierkorb kommen.")
            ]
        default: []
        }
    }
}
