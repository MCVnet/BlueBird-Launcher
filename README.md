<img src="docs/images/logo.png" width="104" alt="BlueBird-Launcher-Logo">

# BlueBird Launcher

Installiere, öffne und aktualisiere Folder, Sync, Warble, Bluebird Type & Speak und Lastcall aus einer zentralen macOS-App.

**macOS 14 oder neuer · Apple Silicon und Intel · Universal-DMG**

[Aktuelle Version herunterladen](https://github.com/MCVnet/BlueBird-Launcher/releases/latest) · [Änderungsindex](CHANGELOG.md) · [Probleme melden](https://github.com/MCVnet/BlueBird-Launcher/issues)

## Wichtigste Funktionen

### Installieren und aktualisieren

Die offiziellen GitHub-Quellen sind voreingestellt. Der Launcher prüft passende Downloads und installiert freigegebene Pakete im Hintergrund. Unter **Updates** aktualisierst du auch den Launcher selbst.

### Apps und Funktionen finden

Die Filter **Alle Apps**, **Installiert** und **Updates** stehen über dem Raster. Jede App-Karte zeigt das BlueBird-Icon, den Versionsstand und die wichtigsten Funktionen. Für verfügbare GitHub-Pakete wird die Downloadgröße des passenden DMGs angezeigt. **⌘K** fokussiert die Suche und **⌘1** oder **⌘2** wechseln die Ansicht.

### Installationsordner wählen

Neue Apps werden standardmäßig unter **Programme** (`/Applications`) installiert. Unter **Einstellungen** kannst du den Standardordner ändern. Unter **App-Details → Verwalten** kannst du für jede App einen eigenen Ordner wählen. Ein Update ersetzt das vorhandene App-Bundle an seinem bisherigen Pfad.

### Versionen und lokale Apps verwalten

Über das App-Menü rufst du stabile ältere GitHub-Versionen, Versionshinweise und das Repository auf. Du kannst Apps anheften, ausblenden, Startargumente festlegen und mit **+** vorhandene macOS-Apps hinzufügen.

### Deinstallation mit Vorschau

Vor der Entfernung zeigt der Launcher das App-Bundle und erkannte app-spezifische Dateien. Die Auswahl wird in den Papierkorb verschoben. Bei Sync gibt es eine gesonderte Auswahl für gespeicherte Zugangsdaten. Prüfe die Vorschau, bevor du bestätigst.

## Installation und erste Schritte

1. Lade das aktuelle Universal-DMG aus den [GitHub Releases](https://github.com/MCVnet/BlueBird-Launcher/releases/latest).
2. Öffne das DMG einmalig, ziehe **BlueBird Launcher** nach **Programme** und öffne die installierte App.
3. Wähle unter **Alle Apps** bei der gewünschten App **Installieren**. Bluebird Type & Speak benötigt Apple Silicon. Über **⌘R** fragst du die neuesten GitHub-Versionen ab. Die danach verfügbaren Direktupdates startest du unter **Updates**.

Direktupdates benötigen ein zur Architektur passendes GitHub-DMG. Der Launcher prüft Prüfsumme, Signatur, Bundle-ID und Version vor dem Austausch. Ältere Ad-hoc-Pakete können weiterhin einen manuellen Installationsschritt erfordern.

## Screenshots

![Launcher-Katalog mit den wichtigsten Funktionen der Suite-Apps](docs/images/catalog.png)

## BlueBird Suite

[BlueBird Folder](https://github.com/MCVnet/BlueBird-Folder) · [BlueBird Sync](https://github.com/MCVnet/BlueBird-Sync) · [BlueBird Warble](https://github.com/MCVnet/BlueBird-Warble) · [Bluebird Type & Speak](https://github.com/MCVnet/BlueBird-Type-and-Speak) · [BlueBird Lastcall](https://github.com/MCVnet/BlueBird-Lastcall)

## Bauen

Voraussetzungen sind macOS 14 oder neuer und Swift 6 mit den macOS Command Line Tools oder Xcode.

```bash
./build.sh
open "dist/BlueBird Launcher.app"
./Tools/package.sh
```

Der lokale Standardbuild verwendet die Architektur des Build-Macs und eine Ad-hoc-Signatur. Mit `./build.sh --universal` erstellt Xcode einen Build für Apple Silicon und Intel. Ein bestimmtes macOS SDK kannst du über `--sdk PATH` auswählen. Für den Vertrieb mit Developer ID kann eine vorhandene Signaturidentität über `BLUEBIRD_SIGN_IDENTITY` gewählt werden. Das Verpackungsskript legt das DMG und dessen Prüfsumme in `dist` ab.

## Release-Pakete für direkte Updates

`Tools/notarize-release.sh` erstellt aus einem vorhandenen BlueBird-App-Bundle ein signiertes DMG mit Apple-Notarisierung. Das Skript arbeitet auf einer Kopie, überprüft die Bundle-ID, signiert enthaltene Hilfsprogramme und validiert die App mit Gatekeeper vor dem Verpacken. Beide Notarisierungstickets werden angeheftet, damit der Launcher auch die aus dem DMG extrahierte App prüfen kann.

Auf dem Release-Mac werden eine gültige **Developer ID Application**-Identität und ein vorhandenes `notarytool`-Schlüsselbundprofil benötigt. Das Skript liest deren Namen aus `BLUEBIRD_SIGN_IDENTITY` und `BLUEBIRD_NOTARY_PROFILE`. Mit `--plan` prüft es das Eingabebundle und zeigt die geplante Datei ohne Signierung oder Upload.

```bash
./Tools/notarize-release.sh --plan "dist/BlueBird Launcher.app" BlueBird-Launcher 0.3.6 15 dist
```

Der zweite Parameter ist der Release-Name des Projekts. Die folgenden Parameter geben Version, Buildnummer und Ausgabeordner an. Die im Bundle gesetzte Version muss zum GitHub-Tag passen, damit der Launcher die Aktualisierung akzeptiert.

## Herkunft

Der Installations- und Update-Workflow ist von [Craft Launcher](https://github.com/storytold/craft-launcher) inspiriert. BlueBird Launcher verwendet SwiftUI, AppKit und das BlueBird-Logo. Lizenz siehe [LICENSE](LICENSE).
