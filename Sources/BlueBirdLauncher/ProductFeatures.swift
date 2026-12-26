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
        case Self.typeAndSpeakID: "Textbearbeitung"
        case Self.lastcallID: "App-Updates"
        default: nil
        }
    }

    func cardTint(for scheme: ColorScheme) -> Color {
        let dark = scheme == .dark
        let hex: UInt32 = switch id {
        case Self.folderID: dark ? 0x83BAFF : 0x254E91
        case Self.syncID: dark ? 0x71D7C2 : 0x17675A
        case Self.lastcallID: dark ? 0xFFAD99 : 0x973E38
        case Self.warbleID: dark ? 0xD3A7F3 : 0x70418E
        case Self.typeAndSpeakID: dark ? 0xF5C66D : 0x80560E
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
        case Self.typeAndSpeakID:
            [
                .init("Korrigieren und überarbeiten", "pencil.line", "Bearbeite markierten Text per Kurzbefehl und prüfe das Ergebnis in der Vorschau, bevor du es übernimmst."),
                .init("Übersetzen", "globe", "Übersetze markierten Text ins Englische, Spanische oder Französische."),
                .init("Lokal auf dem Mac", "internaldrive", "Verarbeite Texte mit einem lokalen Modell auf Apple Silicon. Lade dazu ein Modell in der App herunter oder wähle eine vorhandene GGUF-Datei aus."),
                .init("Eigene Schreibstile", "text.badge.star", "Wähle ein Stilprofil oder hinterlege eigene Beispiele für die Überarbeitung.")
            ]
        case Self.lastcallID:
            [
                .init("Updateübersicht", "arrow.down.circle", "Prüfe Sparkle, GitHub, Electron, Homebrew und den Mac App Store."),
                .init("Menüleiste", "bell", "Sieh verfügbare Updates in der Menüleiste und aktiviere macOS-Mitteilungen."),
                .init("Versionssicherung", "arrow.counterclockwise", "Hole die vorherige App-Version nach einer Direktinstallation zurück.")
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

extension Product {
    var overviewDescription: String {
        switch id {
        case Self.folderID:
            """
            BlueBird Folder ist ein Dateimanager für Arbeitsabläufe, bei denen du zwei Orte gleichzeitig im Blick behalten willst. Öffne zum Beispiel ein Projekt links und eine Freigabe rechts, vergleiche die Inhalte und kopiere oder verschiebe Dateien zwischen den Ansichten.

            Die Ansichten haben eigene Tabs. Favoriten und Arbeitsbereiche bringen dich zurück zu regelmäßig genutzten Orten. Du kannst lokale Dateien, Archive sowie unterstützte Server und Cloud-Speicher in derselben Oberfläche durchsuchen. Beim Stapelumbenennen zeigt dir die Vorschau die neuen Dateinamen vor der Ausführung.
            """
        case Self.syncID:
            """
            BlueBird Sync gleicht Dateien zwischen zwei Ordnern ab. Die Ordner können auf deinem Mac, einem externen Laufwerk oder einer eingebundenen Netzwerkfreigabe liegen. Pro Aufgabe bestimmst du, ob Änderungen in eine Richtung oder in beide Richtungen übernommen werden.

            Vor dem Anwenden zeigt eine Vorschau die geplanten Kopier- und Löschaktionen sowie mögliche Konflikte. Du kannst Aufgaben manuell, nach Zeitplan oder durch Ereignisse auslösen. Im Verlauf siehst du die ausgeführten Änderungen und kannst gesicherte Dateiversionen wiederherstellen.
            """
        case Self.warbleID:
            """
            BlueBird Warble wandelt Gesprochenes auf deinem Mac in Text um. Starte ein Diktat per Kurzbefehl und füge den erkannten Text in die aktive App ein. Vorhandene Audio- und Videodateien kannst du ebenfalls transkribieren.

            Für Besprechungen nimmt Warble mit deiner Freigabe das Mikrofon und optional den Systemton auf. Die Transkription läuft mit lokalen Modellen. Im Verlauf kannst du frühere Ergebnisse erneut öffnen und für deine weitere Arbeit kopieren oder speichern.
            """
        case Self.typeAndSpeakID:
            """
            Bluebird Type & Speak bearbeitet markierten Text direkt aus deiner Mac-App. Starte die Korrektur, Überarbeitung oder Übersetzung per Kurzbefehl. In der Vorschau kannst du den Vorschlag prüfen, kopieren oder in der Quell-App übernehmen. Für Überarbeitungen kannst du eigene Schreibstile hinterlegen.

            Die App benötigt einen Mac mit Apple Silicon und macOS 14 oder neuer. Gib beim ersten Start die Apps frei, in denen du Text bearbeiten möchtest. Lade anschließend in Bluebird Type & Speak ein lokales Modell herunter oder wähle eine vorhandene GGUF-Datei. Deine Texte werden auf dem Mac verarbeitet.
            """
        case LauncherUpdate.bundleID:
            """
            Der Bluebird Tool Suite Launcher bündelt Folder, Sync, Warble, Bluebird Type & Speak und Lastcall in einem Katalog. Jede Karte zeigt, wofür die App gedacht ist, welche Version verfügbar ist und wie groß der passende Download für diesen Mac ist.

            Der Launcher lädt freigegebene GitHub-Pakete, prüft sie und führt unterstützte Installationen und Updates selbst aus. In der Verwaltung kannst du einen Installationsort festlegen, Versionshinweise lesen, ältere Tool-Versionen auswählen oder die gefundenen App-Dateien vor einer Deinstallation prüfen.
            """
        default:
            description
        }
    }

    var previewResource: String? {
        switch id {
        case Self.folderID: "Folder"
        case Self.syncID: "Sync"
        case Self.warbleID: "Warble"
        case LauncherUpdate.bundleID: "Launcher"
        default: nil
        }
    }

    var previewDescription: String {
        switch id {
        case Self.folderID: "Zwei Dateiansichten in BlueBird Folder"
        case Self.syncID: "Aufgabenübersicht in BlueBird Sync"
        case Self.warbleID: "Diktatansicht in BlueBird Warble"
        default: "Rasteransicht im Bluebird Tool Suite Launcher"
        }
    }
}
