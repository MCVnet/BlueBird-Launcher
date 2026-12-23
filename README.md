# BlueBird Launcher

<img src="Resources/BlueBirdLauncher.png" alt="BlueBird Launcher Logo" width="64">

BlueBird Launcher ist die Zentrale für Bluebird Folder, BlueBird Sync, BlueBird Warble und weitere macOS-Apps. Er zeigt installierte Versionen, öffnet Apps aus dem Katalog oder der Menüleiste und kann sie über öffentliche GitHub-Releases installieren und aktualisieren.

## Erste Schritte

1. Öffne den Launcher. Die Ansichten **Alle Apps**, **Installiert** und **Updates** stehen als Raster und Liste zur Verfügung. Folder, Sync und Warble erscheinen mit ihrem App-Icon und einer Kurzbeschreibung. Bei selbst hinzugefügten Apps kannst du die Kurzbeschreibung in den App-Details bearbeiten.
2. Ist Folder, Sync oder Warble an einem anderen Ort gespeichert, öffne beim entsprechenden Eintrag **Einrichten** und wähle das vorhandene App-Bundle aus. Über **+** kannst du weitere installierte macOS-Apps hinzufügen.
3. Für [Folder](https://github.com/MCVnet/BlueBird-Folder/releases), [Sync](https://github.com/MCVnet/BlueBird-Sync/releases) und [Warble](https://github.com/MCVnet/BlueBird-Warble/releases) sind die offiziellen GitHub-Quellen hinterlegt. In den App-Details kannst du ein anderes öffentliches Repository angeben. Ein leer gespeichertes Feld deaktiviert die Quelle.
4. Über **Nach Updates suchen** oder mit **⌘R** kannst du GitHub unmittelbar abfragen. Die Einstellungen bieten stündliche Prüfungen, Mitteilungen und die Wahl zwischen Systemdarstellung, Hell und Dunkel.

Für die Direktinstallation benötigt das neueste stabile Release ein passendes `.dmg` mit SHA-256-Digest in der GitHub-API. Ein universelles Image kann auf beiden Architekturen installiert werden. Eindeutige architekturspezifische Images haben Vorrang. Der Launcher prüft Digest, Codesignatur, Bundle-ID und Release-Version. Direkt installierbare neue Apps landen in `~/Applications`. Updates ersetzen die gewählte Installation am bisherigen Pfad, nachdem die App beendet wurde. Wenn die direkte Installation nicht möglich ist, legt der Launcher das geprüfte DMG in **Downloads** ab und zeigt es im Finder. Unter **Updates** steht die installierte neben der verfügbaren Version.

## App-Verwaltung und Release-Archiv

Wähle unter **Einstellungen → Installation** den Standardordner. In den App-Details lässt sich pro App ein anderer Ordner für Neuinstallationen festlegen. Installierte Apps werden an ihrem bisherigen Speicherort aktualisiert.

Im App-Menü stehen Versionshinweise, Versionsauswahl, Anheften, Ausblenden und Startoptionen. Der Versionsdialog lädt stabile Veröffentlichungen aus dem zugehörigen GitHub-Repository.

Jede veröffentlichte Version erhält einen eigenen GitHub-Tag mit signiertem DMG, SHA-256 und Versionshinweisen. Frühere Releases bleiben im jeweiligen Repository abrufbar. Die Archivprüfung kontrolliert Launcher, Folder, Sync und Warble über die GitHub-API.

## Launcher selbst aktualisieren

Ab Version 0.2.0 prüft der Launcher sein eigenes [GitHub-Repository](https://github.com/MCVnet/BlueBird-Launcher/releases) auf neuere stabile Releases. Bei einem verfügbaren Update prüft **Update laden** das passende DMG anhand der GitHub-Prüfsumme sowie der Bundle-ID, Signatur und Version. Bei einem direkt installierbaren Release tauscht er die App aus und startet sie neu. Schlägt das Öffnen fehl, wird die bisherige App wiederhergestellt. Ad hoc signierte Releases legt der Launcher als geprüftes DMG in **Downloads** ab und zeigt sie im Finder. Auf einem schreibgeschützten Installationsmedium oder bei einem Release ohne passendes DMG führt der GitHub-Link zur Release-Seite.

Version 0.1.0 wird einmalig über das neue DMG aktualisiert. Der Ad-hoc-Release ist nicht bei Apple notarisiert. Beim Neustart gelten die üblichen macOS-Sicherheitsprüfungen.

## Bauen

Voraussetzungen sind macOS 14 oder neuer und Swift 6 mit den macOS Command Line Tools oder Xcode.

```bash
./build.sh
open "dist/BlueBird Launcher.app"
./Tools/package.sh
```

Der lokale Standardbuild verwendet die Architektur des Build-Macs und eine Ad-hoc-Signatur. Mit `./build.sh --universal` erstellt Xcode einen Build für Apple Silicon und Intel. Für den Vertrieb mit Developer ID kann eine vorhandene Signaturidentität über `BLUEBIRD_SIGN_IDENTITY` gewählt werden. Das Verpackungsskript legt das DMG und dessen Prüfsumme in `dist` ab.

## Herkunft

Der Installations- und Update-Workflow ist von [Craft Launcher](https://github.com/storytold/craft-launcher) inspiriert. BlueBird Launcher verwendet SwiftUI, AppKit und das BlueBird-Logo. Lizenz siehe [LICENSE](LICENSE).
