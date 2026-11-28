# Cortex Desk für Windows bauen (Tauri 2)

Cortex Desk zeigt unter Windows dasselbe versionierte Desk-Regelwerk (Regeln,
Vorlagen) wie auf dem Mac. Die Inhalte sind fest in das
Programm eingebaut; es werden keine Patientendaten gespeichert. Die Lizenz
liegt wie auf dem Mac im Cortex-Datenordner, unter Windows
`%APPDATA%\Cortex\lizenz.json`.

## Was unter Windows anders ist

| Bereich | macOS | Windows |
|---|---|---|
| Paket | `.app`/`.dmg` (`bundle.targets` unverändert) | NSIS-Installer und MSI (`app/src-tauri/tauri.windows.conf.json`) |
| Startziel im Andock-Manifest (`apps/cortex-desk.json`) | Bundle-Kennung `de.sanexio.cortex-desk` | Pfad der laufenden `.exe` (`Startziel::WindowsExe`) |
| Updates | privater, signierter Kanal mit Apple-Prüfung | **nicht eingerichtet**: Die Befehle melden „Updatekanal nicht eingerichtet" bzw. eine klare Fehlermeldung (`app/src-tauri/src/updates_aus.rs`). Neue Version = neuen Installer ausführen. |

## Voraussetzungen (Windows 11, x64)

| Werkzeug | Installation |
|---|---|
| Node.js >= 24 | `winget install OpenJS.NodeJS.LTS` |
| Rust stable, MSVC | `winget install Rustlang.Rustup`, dann `rustup default stable-x86_64-pc-windows-msvc` |
| Visual Studio Build Tools, C++ | `winget install Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"` |
| WebView2 | auf Windows 11 vorinstalliert; der Installer lädt sie sonst nach |
| Git | `winget install Git.Git` |

Die Rust-Kiste hängt über relative Pfade an **`cortex-app-core`**. Beide
Repositorys müssen deshalb nebeneinander liegen. Beim ersten Bau lädt die
Tauri-CLI NSIS und WiX von GitHub. Für das MSI muss die optionale
Windows-Funktion **VBScript** aktiv sein; fehlt sie, mit `-Bundles nsis` bauen.

## Bauen

```powershell
mkdir C:\src; cd C:\src
git clone https://github.com/Sanexio/cortex-app-core.git
git clone https://github.com/Sanexio/cortex-desk.git
cd cortex-desk
git switch windows-port-20261126
powershell -NoProfile -ExecutionPolicy Bypass -File .\app\windows\build-windows.ps1
```

Das Skript prüft die Voraussetzungen und `..\cortex-app-core`. Danach führt es
`npm ci` aus, dann die Tests `cargo test --locked` und `npm test`, und zum
Schluss `tauri build --bundles nsis,msi`. Am Ende gibt es Pfade, Größen und
SHA-256 der Pakete aus. Bei einem Fehler endet es mit Exit-Code 1.
Optionen: `-Bundles nsis`, `-SkipNpmCi`, `-SkipTests`.

## Artefakte

| Datei | Pfad |
|---|---|
| NSIS-Installer (systemweit, Administratorrechte) | `app\src-tauri\target\release\bundle\nsis\Cortex Desk_0.1.0_x64-setup.exe` |
| MSI-Paket | `app\src-tauri\target\release\bundle\msi\Cortex Desk_0.1.0_x64_de-DE.msi` |
| Programm ohne Installer | `app\src-tauri\target\release\cortex-desk-app.exe` |

## Prüfen am PC

1. Installieren und starten: Das Fenster „Cortex Desk" öffnet sich.
2. Ohne Lizenz zeigt die App „nicht gebucht" bzw. einen Lizenzhinweis. Das ist
   richtig. Inhalte erscheinen erst mit einer gültigen, signierten Lizenz.
3. `%APPDATA%\Cortex\apps\cortex-desk.json` enthält `"art": "WindowsExe"` und
   den Programmpfad.
4. „Nach Updates suchen" meldet, dass Updates unter Windows nicht eingerichtet sind.

## Bekannte Lücken

- **Keine Codesignatur.** SmartScreen warnt mit „Unbekannter Herausgeber".
- **Kein Auto-Update** unter Windows (siehe oben).
- Auf dem Mac geprüft sind nur `cargo check --target x86_64-pc-windows-msvc`
  und die Konfiguration. Der C-Teil von `ring` wurde dabei nur mit
  Ersatz-Headern übersetzt. Paketbau, WebView2 und Start sind erst am PC belegt.
