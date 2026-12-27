# LP-Scanner

iPhone-App, die Schallplatten live erkennt, den Discogs-Preis zeigt und Inserate vorbereitet.

## Aufs iPhone bringen

### 1. Projekt zu GitHub
1. Kostenloses Konto auf github.com anlegen.
2. Oben rechts **+ → New repository**, Name `LP-Scanner`, **Private**, **Create repository**.
3. Auf **uploading an existing file** klicken.
4. ZIP entpacken, den Ordner öffnen, **alles darin** markieren (auch den Ordner `.github`) und ins Browserfenster ziehen.
5. **Commit changes** klicken. Der Bau startet von selbst.

### 2. App herunterladen
1. Reiter **Actions** → oberster Lauf. Warten, bis der Haken grün ist.
2. Unten bei **Artifacts** auf `LP-Scanner-ipa` klicken und die ZIP entpacken. Darin liegt `LP-Scanner.ipa`.

Rotes Kreuz? Den Text unter „Diese Zeilen an Claude schicken“ kopieren und schicken.

### 3. Installieren (Windows)
1. iTunes von apple.com installieren, nicht aus dem Microsoft Store. Dann Sideloadly von **sideloadly.io**.
2. iPhone per Kabel anschließen und „Vertrauen“ tippen.
3. `LP-Scanner.ipa` in Sideloadly ziehen, Apple-ID eintragen, **Start**.
4. iPhone: **Einstellungen → Allgemein → VPN & Geräteverwaltung** → Apple-ID → Vertrauen.
5. iPhone: **Einstellungen → Datenschutz & Sicherheit → Entwicklermodus** einschalten, Neustart.

Nach 7 Tagen Schritt 3 wiederholen, immer mit derselben Apple-ID. Die App vorher **nicht löschen**, dann bleibt die Sammlung erhalten.

### 4. Discogs verbinden
1. Kostenloses Konto auf discogs.com anlegen.
2. In der App: **Einstellungen → Discogs öffnen und Token erstellen → Generate new token**.
3. Token einfügen, **Prüfen und speichern**.
4. Für Preise je Zustand: bei Discogs die Verkäufer-Einstellungen ausfüllen.

### 5. Verkaufsfotos
Bei einer Platte auf **Verkaufen → Verkaufsfotos scannen** tippen. Cover ruhig unter die Kamera legen, die App löst von selbst aus. Danach Hintergrund wählen und **Sichern**.

### 6. Schneller verkaufen (freiwillig)
In der App unter **Einstellungen → Schnell einfügen** steht, wie du mit zweimal Tippen auf die iPhone-Rückseite den nächsten Inseratstext kopierst.

## So ist die App aufgebaut

| Ordner | Aufgabe |
|---|---|
| `LPScanner/Kamera` | Holt Kamerabilder, findet Rechtecke, liest Text und Barcodes (Apple Vision, auf dem Gerät) |
| `LPScanner/Logik` | Verfolgt Cover über mehrere Bilder, macht aus Text Suchanfragen, prüft Treffer, schreibt Inserate |
| `LPScanner/Dienste` | Fragt Discogs ab, speichert Token und Sammlung |
| `LPScanner/Ansichten` | Alles, was man sieht |
| `LPScannerTests` | Automatische Tests der Logik |

`Dienste/Vorfuehrung.swift` enthält erfundene Beispielplatten für die Browser-Vorschau und ist in der iPhone-App nicht enthalten.
