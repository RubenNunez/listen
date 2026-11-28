# Version und Fähigkeiten eines Builds prüfen

`bin/listen -cli diagnostics --json` beschreibt das ausgewählte App-Artefakt. Der Befehl startet weder Mikrofon noch Modelle, lädt keine Themen oder Zugangsdaten und verändert keinen laufenden Sprachkanal. Ohne `--json` erscheinen dieselben Felder als Text.

`ios/Tools/build-cli.sh` trägt den vollständigen Git-Commit und den Zustand des Arbeitsbaums vor dem Build in das App-Bundle ein. Ein nicht sauberer Arbeitsbaum erhält `source_dirty: true`; der Commit allein bezeichnet dann nicht den vollständigen Quellstand. Ignorierte Build-Produkte beeinflussen diesen Wert nicht. Direkte Xcode-Builds ohne diese Angaben melden `source_revision` und `source_dirty` als `null`, statt den aktuellen Checkout für den gebauten Stand auszugeben. Eigene Build-Aufrufe können `LISTEN_SOURCE_REVISION` und `LISTEN_SOURCE_DIRTY` explizit setzen.

Die Diagnose unterscheidet den im Code unterstützten Themen-CLI-Protokollstand vom deklarierten Bundle-Wert. Ein neuerer, separat installierter Sprachkanal ist damit keine Fähigkeit dieses Builds. `agent_voice_bridge_supported: false` beschreibt den veröffentlichten Stand: Er enthält noch keinen Host für den Sprachkanal einer bestehenden Claude-/Codex-Sitzung. Ein GUI-Build darf einen solchen älteren lokalen Host nicht automatisch ersetzen. Die Herkunft und Veröffentlichung dieses Hosts sowie seine Busy-Tests bleiben eigene Aufgaben.

`runtime_configuration: not_inspected` und die leeren Modellfelder sind ausdrücklich keine Aussage über das aktuell gewählte Sprach- oder Inferenzmodell. Diese Angaben hängen vom Thema beziehungsweise der Sitzung ab. Der Diagnosebefehl liest sie nicht aus privaten Einstellungen aus. Die Schema-Version dieser Ausgabe ist `1`; neue Felder dürfen hinzukommen.

Prüfstand: 28. November 2026. Teilumsetzung von Issue #20; keine Abnahme der Terminal-, Claude- oder Codex-Sprachbrücke.
