# Legends Village — iOS-App (AltStore)

Native iOS-Hülle (Capacitor) für **Legends of the Village**.
Die App lädt das Spiel vom Railway-Server:
`https://dorf-spiel-production.up.railway.app`

**Wichtig:** Spiel-Updates kommen über den Server und sind sofort in der App —
dafür braucht es **keine** neue IPA. Eine neue IPA braucht es nur, wenn sich
die Hülle ändert (Icon, Name, native Plugins, iOS-Anpassungen).

## Was hier liegt

| Pfad | Inhalt |
|---|---|
| `capacitor.config.json` | App-ID `de.legends.village`, Name, Server-URL |
| `www/index.html` | Fallback-Ladeseite (normalerweise lädt Capacitor direkt die Server-URL) |
| `ios/` | Xcode-Projekt (per Capacitor erzeugt, Icon + Splash eingebaut) |
| `resources/icon.png` | App-Icon 1024×1024 (Motiv A: Wächterin, ab 1.0.1) |
| `resources/splash.png` | Startbildschirm mit Logo |
| `.github/workflows/build-ipa.yml` | Baut auf macOS eine **unsignierte** IPA |
| `altstore/source.json` | AltStore-Update-Quelle (echte GitHub-Release-URLs eingetragen) |
| `scripts/update-source.mjs` | Trägt neue Version in die Source-JSON ein |
| `ios/App/App/loading-winter.mp3` | Lucas Ladebildschirm-Sound, native Startmusik |
| `ios/App/App/AppDelegate.swift` | Startmusik (AVAudioPlayer) + JS-Bridge |

Anzeigename auf dem Home-Screen: **Legends Village** (ab 1.0.1),
Bundle-ID unverändert `de.legends.village`.

## Native Startmusik (ab 1.0.1)

Die Musik des ersten Bildschirms (`loading-winter.mp3`, in der App
gebündelt) startet direkt nach dem Öffnen, ohne Tippen, im Loop, und
stoppt beim Betreten des Dorfs. Musik-Einstellung und -Lautstärke aus dem
Spiel werden respektiert (in `UserDefaults` gespeichert, Lautstärke
0,75 × Musik-Regler wie im Web). Der Web-Lade-Sound wird in der App stumm
geschaltet, damit derselbe Track nicht doppelt läuft.

Stopp-Signal: Die Hülle fragt den Spielzustand in der WebView ab
(`loadScreenOn`/`S.music`/`S.sound`/`S.musicVol`), das Spiel muss dafür
nichts ändern. Zusätzlich gibt es eine JS-Bridge für später:

```js
window.LegendsStartMusic.entered();            // Dorf betreten -> Stopp
window.LegendsStartMusic.firstScreen();        // zurück auf Login -> Start
window.LegendsStartMusic.setSettings(music, sound, volume); // volume 0-100
// oder direkt:
window.webkit.messageHandlers.legendsStartMusic.postMessage({action: 'entered'});
```

## IPA bauen (GitHub Actions, kostenlos)

Voraussetzung: Dieses Projekt liegt in einem GitHub-Repo (privat geht auch,
macOS-Minuten sind bei privaten Repos begrenzt; öffentlich = kostenlos).

1. Repo auf GitHub anlegen, Projekt hochladen (ohne `node_modules/`).
2. Bauen, Variante A (manuell): GitHub → **Actions** → „IPA bauen“ →
   **Run workflow** → Version eintragen → IPA danach als Artefakt herunterladen.
3. Bauen, Variante B (Release, empfohlen): Tag setzen, z. B. `v1.0.0` pushen.
   Der Workflow baut die IPA und hängt sie an ein GitHub-Release.
   Die Release-Download-URL kommt dann in die AltStore-Source.

Die IPA ist bewusst **unsigniert**. AltStore signiert sie auf dem iPhone mit
Lucas Apple-ID. Kein Apple-Developer-Account nötig, keine Zahlung.

## AltStore: Installation (einmalig, Luca)

1. AltStore auf dem iPhone installieren (Anleitung: altstore.io).
2. In AltStore mit der eigenen Apple-ID anmelden.
   **Passwort nur in AltStore selbst eingeben, niemals weitergeben.**
3. Quelle hinzufügen: AltStore → **Browse** → **Sources** → **+** →
   URL der `source.json` einfügen (siehe Hosting unten).
4. „Legends of the Village“ in der Quelle öffnen → **Installieren**.
5. App starten, mit Spiel-Konto einloggen. Fertig.

Ohne Quelle geht es auch direkt: IPA-Datei in AltStore öffnen
(**My Apps** → **+** → IPA auswählen). Dann gibt es aber keine
automatischen Update-Hinweise.

## Updates anzeigen lassen (AltStore-Source)

AltStore prüft die `source.json` beim Öffnen. Steht dort eine höhere
Version als installiert, zeigt AltStore das Update an.

Ablauf bei jeder neuen App-Version:

1. Version erhöhen, Tag pushen (z. B. `v1.0.1`) → GitHub baut IPA + Release.
2. Source aktualisieren:
   `node scripts/update-source.mjs 1.0.1 <Release-Download-URL> <IPA-Datei> "Was ist neu"`
3. Aktualisierte `altstore/source.json` auf den Host hochladen
   (**gleiche URL wie immer**, sonst findet AltStore sie nicht).
4. Luca öffnet AltStore → Update wird angezeigt → **Aktualisieren**.

### Hosting für source.json + Icon + IPA

Die Vorlage enthält Platzhalter `https://DEIN-HOST/...` — ersetzen durch:

- **GitHub (empfohlen, kostenlos):** IPA als Release-Datei,
  `source.json` + `icon-512.png` per Raw-URL aus dem Repo
  (`https://raw.githubusercontent.com/USER/REPO/main/altstore/source.json`).
  Achtung: Bei privatem Repo sind Raw-URLs nicht öffentlich erreichbar,
  dann Repo öffentlich machen oder anderen Host nehmen.
- **Railway-Server:** `source.json` + Icon als statische Dateien vom
  Spiel-Server ausliefern (z. B. `/altstore/source.json`). IPA nicht auf
  Railway legen (Dateigröße/Traffic), dafür GitHub Releases nehmen.

## 7-Tage-Auffrischen (normales AltStore)

Mit kostenloser Apple-ID signierte Apps laufen 7 Tage. Danach in AltStore
auf **Auffrischen** drücken (iPhone + PC mit AltServer im gleichen WLAN,
oder AltStore-Hintergrund-Auffrischung aktivieren). Spielstand bleibt auf
dem Server, geht nicht verloren. AltStore PAL (EU) hat diese Grenze nicht.

## Lokal weiterentwickeln

```bash
npm install
npx cap sync ios        # Web-Assets + Config ins iOS-Projekt
npx capacitor-assets generate --ios   # Icon/Splash neu erzeugen
```

Zum echten Bauen/Signieren lokal braucht es einen Mac mit Xcode —
hier läuft Linux, deshalb baut GitHub Actions die IPA.

## Noch offen für die erste echte IPA

1. Luca legt einmalig das öffentliche Repo
   `Knuspi-Studios/legends-of-the-village-app` an (leer, ohne README)
   und wählt es in der Muse-GitHub-App-Installation aus.
   (Die Integration darf selbst keine Repos erstellen: 403.)
2. Danach lädt Muse das Projekt hoch (39 Textdateien; PNGs liegen als
   Base64 in `assets-base64/` und werden im Workflow wiederhergestellt).
   Der Push auf `main` startet automatisch Build + Release v1.0.0
   mit IPA und `icon-512.png`.
3. AltStore-Quelle (nach dem Upload):
   `https://raw.githubusercontent.com/Knuspi-Studios/legends-of-the-village-app/main/altstore/source.json`
   IPA: `https://github.com/Knuspi-Studios/legends-of-the-village-app/releases/download/v1.0.0/Legends-of-the-Village-1.0.0.ipa`
4. IPA-Größe (`size`) in `source.json` nach dem ersten Release eintragen.
5. IPA per AltStore auf Lucas iPhone installieren und testen
   (Login, Dorf, Ton, Querformat).
