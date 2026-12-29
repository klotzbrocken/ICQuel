# ICQuel · Audit und Nachprüfung

Die 13 Befunde beziehen sich auf [Version 1.1, Build 2, Commit `970b2f2`](https://github.com/klotzbrocken/ICQuel/tree/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273). Die GitHub-Links in den Detailabschnitten beschreiben den ursprünglichen Stand. Die lokalen Links in der folgenden Tabelle führen zu den Korrekturen im Arbeitszweig `codex/msn-xp`.

## Umgesetzte Änderungen

| Nr. | Korrektur | Prüfbeleg |
|---|---|---|
| 1 | [Lokale KI](Sources/AI.swift) beendet einen Auftrag bei Fehler, fehlendem Modell oder leerer Ausgabe. Nur freigegebene iMessages gelangen in die Zusammenfassung. Die Freigabe benennt den Anbieter. | [Keine HTTP-Anfrage trotz gespeichertem Testschlüssel, kein WhatsApp-Text](Sources/AIRegression.swift) |
| 2 | [KI-Anfragen](Sources/AIHelpers.swift) behalten Anbieter, Modell und Schlüssel. Parallele Lesevorgänge teilen sich ein Ergebnis. Eine nachträgliche Eingabe hat Vorrang. | [Vertauschte Rückmeldungen, Schlüsselwechsel und zwei Antwortformate](Sources/AIRegression.swift) |
| 3 | [Messages](Sources/Bridge.swift) prüft Dienst, Empfänger und Gruppe anhand der Metadaten vor dem Lesen von Text und Anhängen. Der manuelle Import zeigt Metadaten. | [Gemischte SQLite-Datenbank mit Zählern für Inhaltszugriffe](Sources/BridgeRegression.swift) |
| 4 | Der [WhatsApp-Helfer](tools/wa-bridge/index.js) fragt vor der Verarbeitung jeder Nachricht die [App](Sources/WhatsApp.swift). Nur der Selbsttest sammelt Ereignisse. | [Unbekanntes Bild abgelehnt, doppeltes Bild nur einmal geladen, alternative ID zugelassen](tools/test_wa_helper.py) |
| 5 | [Neue Kontakte](Sources/Incoming.swift) erhalten eine interne UUID. Doppelte Nummern und mehrdeutige Adressen sind gesperrt. Bei Altbeständen kann der Nutzer den bisherigen Verlauf ausdrücklich zuordnen. | [Nummernkollisionen, Ländervorwahlen, gelöschte Kontakte und Zuordnung im Altbestand](Sources/BridgeRegression.swift) |
| 6 | [Alle Editoren, Weiterleitungen und Chatanfragen](Sources/Delivery.swift) bestätigen Text und Dateien getrennt. Nur offene Teile werden wiederholt. Ein Beleg braucht Empfänger und Quell-ID. | [Ausfall, Teilfehler, doppelte Bestätigung, Echo und Weiterleitung bei bestehendem Entwurf](Sources/Delivery.swift) |
| 7 | [Automatische Antworten](Sources/AIHelpers.swift) prüfen Freigabe und Empfänger direkt vor der Übergabe. Nur eine erfolgreiche Übergabe löst die Sechsstundensperre aus. Ein unklarer Ausgang pausiert den Kontakt auch nach Neustart. | [Parallele Eingänge, Widerruf, Ablehnung, Zeitüberschreitung und Neustart](Sources/AIRegression.swift) |
| 8 | [Profil und Sicherung](Sources/ProfileFiles.swift) werden geprüft. Die Wiederherstellung erhält die beschädigte Datei. Bei Schreibfehlern erscheint eine Warnung mit Wiederholungsoption. | [Beschädigte, fehlende oder schreibgeschützte Dateien und Wiederherstellung alter Verläufe](Sources/StorageRegression.swift) |
| 9 | [Der gesamte Eingangsstapel](Sources/Incoming.swift) wird gemeinsam mit dem Fortschritt atomar gespeichert. Spätere Importe ergänzen den Verlauf anhand der Quell-ID. | [Fehlgeschlagener Schreibvorgang, Wiederholung, verspäteter und doppelter Import](Sources/BridgeRegression.swift) |
| 10 | [Theme-Import](Sources/ThemeImport.swift) begrenzt die Daten beim Entpacken auf 80 MB, prüft Dateitypen und ersetzt das Paket erst nach erfolgreicher Validierung atomar. | [Ordner, ZIP, ungültiges Bild, Link, Größenlimit und unveränderte Auswahl](Sources/StorageRegression.swift) |
| 11 | [Der Verlauf](Sources/Transcript.swift) folgt neuen IDs nur am Ende. Beim Lesen älterer Nachrichten erscheint ein Hinweis. Beim Schließen aller Fenster kann kein Hintergrundchat kurzzeitig als gelesen gelten. | [Einträge 301 und 501, identische Zeitstempel](Sources/Delivery.swift) und [aktive und inaktive Fenster](Sources/ThemeRegression.swift) |
| 12 | [Automatisierte Läufe](Sources/DebugHooks.swift) verwenden eine eigene Debug-App, temporäre Daten, Testdatenbanken, lokale GIFs und simulierte Zugänge. Die [Demo](tools/demo.sh) beendet keine laufende App. | [Tests mit künstlichen Profilen und lokalem Helfer](Sources/SelfTest.swift) |
| 13 | [QA](tools/check_snapshots.py) verlangt die richtigen Fenster je Theme, gültige PNGs und sichtbare Inhalte. [Notarisierung](notarize.sh) und Release verlangen den Helfertest. | [Fehlgeschlagener Build ohne Fehlerstichwort, fehlende Chatansicht, leere und beschädigte Datei](tools/test_qa.py) |

## Was sich für bestehende Nutzer ändert

- Wer bisher iMessage-Inhalte mit Cloud-KI verarbeiten ließ, muss dies unter **Preferences → Privacy** erneut erlauben. Die bisherige Bestätigung nannte den Anbieter nicht zuverlässig. Bei einem Wechsel des Cloud-Anbieters oder von lokal zu Cloud wird die Freigabe erneut benötigt. Separate KI-Chatbots nutzen weiterhin ihren Cloud-Anbieter.
- Meldet Messages ein ungewisses Ergebnis, zuerst dort nachsehen. Automatische Antworten lassen sich unter **Preferences → Privacy → Resume replies** wieder aufnehmen. Direkte AppleScript-Übergaben liefern keine eindeutige Nachrichten-ID. In diesem Fall zeigt ICQuel keinen Zustell- oder Lesestatus.
- Offene Text- und Dateientwürfe bleiben bei einem Fenster- oder Theme-Wechsel im Arbeitsspeicher. Beim Beenden der App oder ausdrücklichen Verwerfen werden sie entfernt.
- Mehrdeutige alte Kontakte bleiben bis zur Klärung blockiert. Eine lokale Telefonnummer wird ohne eindeutige Landesvorwahl keiner internationalen Nummer zugeordnet.

## Ergebnis der Offline-Prüfung

Alle 265 Selbsttests und die 20 möglichen Wechsel zwischen den fünf Themes bestanden. Die Fensterprüfung umfasste pro Durchlauf jeweils zwölf Funktionsprüfungen pro Theme, unter anderem zu Entwürfen, Anhängen, Wiederholungen und ungelesenen Nachrichten. Beim zusätzlichen XP-Durchlauf in Originalgröße kamen zwölf weitere hinzu. Insgesamt bestanden 132 Fensterprüfungen.

| Theme | Standard | Vergrößert oder dunkel | Originalgröße |
|---|---:|---:|---:|
| Retro | 37 | 37 | – |
| Modern Mac | 36 | 36 | – |
| Aqua | 37 | 37 | – |
| Classic Mac | 37 | 37 | – |
| Windows XP | 41 | 41 | 13 |
| **Fensteraufnahmen** | **188** | **188** | **13** |

Die Bildprüfung kontrolliert die erwarteten Fenster, das Dateiformat und sichtbare Inhalte. Der manuelle Bildvergleich erfolgte stichprobenartig. Als Vergleich für die [Anmeldung](screenshots/windows-xp-signin.png), [Kontaktliste](screenshots/windows-xp-main.png) und [Unterhaltung](screenshots/windows-xp-message.png) dienten [historische Aufnahmen von MSN Messenger 7.5](https://msn-messenger-7-5.en.lo4d.com/screenshots). Das Anmeldefenster misst bei 1× einschließlich Rahmen 301 × 518 Punkte. Eigene Symbole, die Textdarstellung von macOS, die lokale Anmeldung und die [Funktionen der Chat-Dienste](THEMES.md) weichen vom Original ab.

## Prüfgrenzen

[QA.md](QA.md) dokumentiert die Reproduktion. Die Tests nutzen künstliche Daten und simulierte Anbieter, einschließlich des tatsächlich gebündelten WhatsApp-Helfers im Offline-Modus. Zustellung mit echten Konten, Apple-Intelligence-Ausgaben auf produktiven Chats, macOS-Freigabedialoge, Sparkle-Updates und öffentliche Notarisierung sind gesonderte Integrationsprüfungen.

## Ursprüngliche Befunde und Abnahmekriterien

## P1 · Datenschutz und Versand

### 1. Lokale KI und erlaubte Chats strikt trennen

Die [Datenschutzeinstellungen](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Windows.swift#L307-L322) versprechen lokale Verarbeitung und nennen iMessage. [`Store.withEngine` und `summarizeUnread`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L504-L553) lassen bei fehlendem lokalem Modell die API zu und wählen mit `isLive` auch WhatsApp aus. [`AIChat.complete`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/AI.swift#L167-L173) kann bei ausbleibendem oder leerem lokalem Ergebnis mit vorhandenem Schlüssel Text extern verarbeiten. Die Bestätigung für die Cloud nennt auch bei gewähltem OpenAI-Dienst Anthropic.

- **Änderung** — Ziel und zulässige Dienste je Funktion festlegen. Bei lokaler Auswahl die Funktion bei fehlendem Modell aussetzen und den Grund anzeigen. Für iMessage-Zusammenfassungen `isIM` prüfen. Den gewählten Anbieter vor der Freigabe nennen.
- **Abnahme** — Ein simulierter Ausfall des lokalen Modells erzeugt auch mit hinterlegtem Testschlüssel null HTTP-Anfragen. Bei ungelesenen iMessage- und WhatsApp-Chats enthält die freigegebene Anfrage ausschließlich die iMessage-Texte.

### 2. Anbieterwechsel während einer Anfrage absichern

[`Store.loadKeyAsync`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L234-L274) schreibt ein verspätetes Ergebnis ungeprüft in den aktuell aktiven Zustand. Weitere Aufrufer verlieren während des Ladens ihre Rückmeldung. [`AIChat.post`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/AI.swift#L137-L141) liest den veränderlichen globalen Anbieter beim Erstellen der Anfrage und erneut beim Auswerten der Antwort. Schlüssel, Ziel und Antwortformat können auseinanderlaufen.

- **Änderung** — Anbieter, Modell und Schlüssel gemeinsam pro Auftrag erfassen. Schlüssel je Anbieter laden, parallele Aufrufer auf dasselbe Ergebnis warten lassen und veraltete Ergebnisse von der aktiven Oberfläche fernhalten.
- **Abnahme** — Zwei simulierte Anbieter antworten in umgekehrter Reihenfolge. Jeder Testschlüssel bleibt seinem Ziel zugeordnet, jeder Aufrufer erhält genau ein Ergebnis und jede Antwort wird im ursprünglichen Format gelesen.

### 3. Nur freigegebene Nachrichteninhalte lesen

[`Bridge.incoming`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Bridge.swift#L44-L68) dekodiert Texte und ermittelt Anhangspfade von bis zu 200 neuen Eingängen pro Abfrage. Erst [`Store.bridgePoll`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L441-L479) filtert nach Kontakt und Gruppe. Die [Angabe in den Einstellungen](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Windows.swift#L337-L341), es würden nur importierte Chats gelesen, trifft daher auch bei deaktiviertem automatischem Hinzufügen nicht zu. Die übrigen Inhalte werden in diesem Ablauf normalerweise verworfen.

- **Änderung** — Zuerst Zeilen-ID, Dienst und Chatkennung prüfen. Nur für erlaubte IDs Text und Anhänge abrufen. Den Umfang der Vorschau im manuellen Import getrennt erklären. Automatisches Hinzufügen auch ohne vorhandenen Kontakt ermöglichen.
- **Abnahme** — Eine SQLite-Testdatenbank mit einem erlaubten, einem fremden und einem ausgeblendeten Gruppenchat führt zu genau einem Abruf von Text und Anhangspfaden. Bei aktivierter automatischer Aufnahme funktioniert auch der erste Einzelchat.

### 4. WhatsApp-Medien vor dem Download filtern

[`handleMessage`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/tools/wa-bridge/index.js#L104-L131) lädt Medien herunter und schreibt sie auf die Festplatte, bevor [`waIncoming`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L574-L588) unbekannte Chats verwirft. [`WABridge.handle`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/WhatsApp.swift#L119-L132) sammelt zudem sämtliche Ereignisse dauerhaft im Arbeitsspeicher der laufenden App, obwohl die Liste für den Selbsttest gedacht ist.

- **Änderung** — Vor dem Medienabruf die Freigabe des Chats einschließlich alternativer WhatsApp-Kennungen prüfen. Den Download erst nach Bestätigung durch den Swift-Client starten. Die Ereignisliste ausschließlich im Selbsttest führen.
- **Abnahme** — Ein unbekannter Chat mit Bild verursacht bei ausgeschalteter automatischer Aufnahme keinen Download und keine Datei. Ein importierter Chat erhält das Bild genau einmal. Im normalen Betrieb wächst kein Testprotokoll.

### 5. Empfänger eindeutig zuordnen

[`Store.add`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L280-L293) akzeptiert eine bereits vergebene ICQ-Nummer. Dieselbe Nummer dient als Kontakt-ID, Schlüssel für den Verlauf und Ziel der Suche nach dem ersten passenden Kontakt. Zusätzlich akzeptiert [`Bridge.same`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Bridge.swift#L254-L262) übereinstimmende Nummernenden ab sieben Ziffern. In mehrdeutigen Fällen kann ICQuel Nachrichten dem falschen Kontakt zuordnen.

- **Änderung** — Doppelte Nummern bei Eingabe und Erzeugung abfangen. Mittelfristig eine interne UUID von der angezeigten Nummer trennen. Für iMessage stabile Chatkennungen oder vollständig normalisierte Adressen verwenden. Bei Mehrdeutigkeit die Zuordnung bestätigen lassen und automatische Antworten aussetzen.
- **Abnahme** — Zwei Kontakte mit gleicher Wunsch-ID teilen keinen Verlauf. Zwei Telefonnummern verschiedener Länder mit identischem Ende bleiben getrennt. Es wird keine automatische Antwort an ein mehrdeutiges Ziel übergeben.

### 6. Fehlgeschlagene Sendungen sichtbar und wiederholbar machen

[`SendView`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/NewViews.swift#L137-L143), [`SessionView.send`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Theme.swift#L205-L208) und [`Store.sendText`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L589-L593) protokollieren den Text und spielen den Sendeton vor der Übergabe an den Dienst. [`sendAttachments`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L373-L399) entfernt die Dateien aus dem Entwurf vor der Verbindungsprüfung. [`Bridge.receipt`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Bridge.swift#L232-L251) findet die jüngste ausgehende Nachricht zum Kontakt. Dadurch kann eine ältere Lesebestätigung neben einem fehlgeschlagenen Versand stehen.

- **Änderung** — Einen gemeinsamen Versandweg mit Auftrags-ID, Empfänger, Text, Anhängen und Zustand einführen. Fehlgeschlagene Bestandteile für einen erneuten Versuch behalten. Zustellung nur bei eindeutiger Zuordnung zur konkreten Nachricht anzeigen.
- **Abnahme** — Offline, deaktivierte Bridge und ein simulierter Dateifehler behalten die ungesendeten Inhalte. Beim zweiten Versuch wird nur der fehlgeschlagene Teil übertragen. Eine ältere Lesebestätigung erscheint nie am neuen Text.

### 7. Automatische Antworten erst nach Übergabe sperren

[`maybeAutoReply`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L506-L535) speichert die sechsstündige Sperre vor dem Laden des Schlüssels. Der anschließende erneute Aufruf scheitert an der eigenen Sperre. Auch ein Versandfehler verbraucht das Zeitfenster. Nach längerer KI-Berechnung wird die Freigabe vor dem Versand nicht erneut geprüft. Die [bestehenden Tests](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/SelfTest.swift#L262-L276) prüfen die einzelne Regel.

- **Änderung** — Pro Kontakt eine laufende Bearbeitung vormerken. Vor dem Senden Status, Dienst, Kontakt und Freigabe erneut prüfen. Erst nach erfolgreicher Übergabe die Sperrzeit speichern. Bei unklarem Ausgang keine automatische Wiederholung auslösen.
- **Abnahme** — Zwei gleichzeitige Eingänge bei noch ungeladenem Schlüssel ergeben genau eine Antwort. Ein Widerruf während der Berechnung verhindert den Versand. Ein eindeutig abgelehnter Auftrag sperrt den nächsten zulässigen Eingang nicht.

## P2 · Datenbestand und Themes

### 8. Sicherung bei Lesefehlern erhalten

[`Store.init`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L249-L261) startet bei fehlerhafter JSON-Datei mit Standardwerten. [`Persist.write`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L121-L132) kann beim nächsten Speichern die letzte gute Sicherung durch die defekte Hauptdatei ersetzen. Schreibfehler bleiben unsichtbar.

- **Änderung** — Fehlende und beschädigte Dateien unterscheiden, Sicherung vor dem Überschreiben validieren, Wiederherstellung anbieten und Speicherfehler melden.
- **Abnahme** — Bei defekter Hauptdatei und gültiger Sicherung bleiben alle Kontakte und Verläufe wiederherstellbar. Bei fehlendem Schreibrecht bleibt der letzte gültige Stand erhalten und eine Meldung erscheint.

### 9. Einlesen des Nachrichtenverlaufs ausfallsicher machen

[`bridgePoll`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L455-L479) speichert die höchste Zeilen-ID vor den Nachrichten. Bei einem Abbruch können ungelesene Einträge übersprungen werden. [`addBridgeContact`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L561-L570) und [`addGroupContact`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L600-L611) ersetzen den Verlauf nach dem Hintergrundimport. Zwischenzeitlich eingetroffene Nachrichten können dadurch verschwinden.

- **Änderung** — Einträge anhand der ID ihrer Quelle zusammenführen und die zuletzt verarbeitete Zeile mit dem gesamten Stapel atomar speichern. Damit entfällt auch die wiederholte Kodierung des vollständigen Verlaufs pro Nachricht.
- **Abnahme** — Nach einem simulierten Abbruch mitten im Stapel und einem verspäteten Erstimport ist jede Nachricht genau einmal vorhanden.

### 10. Bestehende Theme-Pakete beim Import schützen

[`Assets.importPack`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Assets.swift#L82-L117) entfernt den Zielordner vor der vollständigen Prüfung. Ein Größen- oder Kopierfehler kann die funktionierende Vorversion löschen. Die Größenprüfung erfolgt erst nach dem Entpacken.

- **Änderung** — In einem temporären Verzeichnis auf demselben Volume entpacken, das Größenlimit schon beim Entpacken durchsetzen, das fertige Paket validieren und erst dann atomar ersetzen.
- **Abnahme** — Ein fehlerhaftes Update mit identischer ID lässt das bisherige Paket, die Auswahl und die Vorschau unverändert.

### 11. Chatfenster auch bei langem Verlauf aktuell halten

[`SessionView`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Theme.swift#L173-L201) scrollt bei Änderungen der Anzahl sichtbarer Nachrichten. Ab 300 bleibt diese Zahl konstant. Ab dem [Speicherlimit von 500](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L290-L293) ändert sich auch der für die Ungelesen-Markierung beobachtete Gesamtzähler nicht mehr.

- **Änderung** — Die stabile ID der jüngsten Nachricht beobachten. Automatisch nur am unteren Rand scrollen und nur bei aktivem, sichtbarem Chat als gelesen markieren.
- **Abnahme** — Wer bis zum Ende gescrollt hat, sieht die 301. und die 501. Nachricht sofort. Wer weiter oben liest, behält die Position und sieht einen Hinweis auf neue Nachrichten.

## Qualitätssicherung vor jedem Release

### 12. Testläufe vom persönlichen Profil trennen

[`SelfTest.persistence`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/SelfTest.swift#L257-L259) liest ausdrücklich die persönliche `store.json`. [`DebugHooks.dummyData`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/DebugHooks.swift#L17-L24) stößt über `addBridgeContact` einen Verlaufsimport an. [`Bridge.dbPath`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Bridge.swift#L9-L13) zeigt ohne Testdatenbank auf die echte Messages-Datenbank. [`Persist.testMode`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Model.swift#L109-L120) berücksichtigt den separaten Theme-Wechseltest nicht. Der [GIF-Dialog](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/Attach.swift#L55-L72) kann einen Schlüssel abfragen oder beim Öffnen Suchergebnisse laden.

- **Änderung** — Für alle automatisierten Modi temporäre Dateien und eigene Einstellungen, eine synthetische Datenbank und lokale GIF-Beispiele verwenden. Echte Dienste nur in ausdrücklich gewählten Integrationstests aktivieren.
- **Abnahme** — Selbsttest, Theme-Wechsel und Screenshots laufen ohne Netzwerk, Schlüsselbund, private Dateien, Freigabedialoge oder Änderungen an der regulären Theme-Auswahl.

### 13. Buildfehler und fehlende Fenster zuverlässig erkennen

[`tools/test.sh`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/tools/test.sh#L3-L6) und [`tools/qa.sh`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/tools/qa.sh#L4-L18) suchen nach dem Wort `error:` im Buildprotokoll. Ein anderer Fehlertext kann unentdeckt bleiben. Die visuelle Prüfung akzeptiert beliebige 20 ausreichend große Dateien. [`build.sh`](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/build.sh#L17-L21) toleriert einen fehlenden WhatsApp-Helfer, dessen [Integrationstest](https://github.com/klotzbrocken/ICQuel/blob/970b2f2e11aadc2d2ff5b83f6d70c97a8561d273/Sources/SelfTest.swift#L200-L212) dann übersprungen wird.

- **Änderung** — Exitcode des Builds und der App auswerten, bei Fehlern das Protokoll ausgeben. Erwartete Fenster pro Theme namentlich prüfen und Bildinhalt stichprobenartig auf Farbunterschiede testen. Vor einer Veröffentlichung den Helfer und seinen Test verbindlich prüfen.
- **Abnahme** — Ein absichtlich fehlgeschlagener Testbuild ohne das Wort `error:`, eine fehlende Chatansicht trotz 20 weiterer Bilder und ein einfarbiges PNG lassen die Prüfung jeweils fehlschlagen. Ein lokaler Build ohne Helfer weist den ausgelassenen Test ausdrücklich aus.
