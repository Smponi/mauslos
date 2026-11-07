# 11 · CI & Dokumentation — P1 (CI) / P2 (Docs)

> read_when: CI-Workflows, README, CLAUDE.md/AGENTS.md, Nutzer-Doku

## CI-Befunde (P1)

1. `ci.yml`: **Lint (Z. 29), Format (Z. 60) und Test (Z. 150) laufen mit `continue-on-error: true`** → CI ist immer grün.
   CLAUDE.md nennt „CI gate order: lint → format → build → test“ — faktisch kein Gate. (Release-Workflow gated korrekt.)
2. „Build Report“ wertet `$?` eines frischen Steps aus (immer 0) — Report lügt.
3. Test-Report-Python druckt Platzhalter („Passed | -“).
4. Nur Debug-Build getestet; kein Release-Build (`-O`) in CI, kein TSan/ASan-Lauf.
5. Kein Shellcheck für `scripts/release/*`.

## Docs-Befunde (P2)

1. CLAUDE.md/AGENTS.md: `HintMode/HintCacheManager.swift` existiert nicht; `UserSettings (@Observable)` in `MouseAction.swift` falsch
   (eigene Datei, `ObservableObject`); „Swift 6 strict concurrency“ falsch (Swift 5 Mode). Agenten werden fehlgeleitet.
2. README: Feature-Liste doppelt („Features“ + „What It Does“), Default-Controls ohne Hint/Grid.
3. RELEASING.md: Sparkle als vorhanden beschrieben; Gatekeeper-Anleitung für macOS ≤ 14.
4. Reviews/Audits auf Deutsch, Code-Doku auf Englisch → für externe Contributor unklar. Sprache festlegen.
5. **Keine Nutzer-Doku:** Quick Start, Modes erklärt, Troubleshooting (Permission hängt → `tccutil reset Accessibility <bundle-id>`),
   Secure-Input-Erklärung, App-Kompatibilitätsliste, Datenschutzerklärung (welche AX-Daten gelesen, nichts verlässt das Gerät).
6. Kein `CHANGELOG.md` im Repo-Root (nur Landing-Daten), **kein `LICENSE`** (öffentliches Repo ohne Lizenz = „all rights reserved“;
   Homebrew/Contributor brauchen Klarheit) und kein `CONTRIBUTING.md` — vor 1.0 entscheiden.

## Belege

- [ci.yml:29](../../.github/workflows/ci.yml), [:60](../../.github/workflows/ci.yml), [:150](../../.github/workflows/ci.yml)
- [CLAUDE.md:69](../../CLAUDE.md), [CLAUDE.md:64](../../CLAUDE.md), [CLAUDE.md:149](../../CLAUDE.md)
- [README.md:21](../../README.md)
- [RELEASING.md:73](../RELEASING.md), [:127](../RELEASING.md)

## Akzeptanzkriterien

- [ ] Absichtlich eingebauter Lint-Fehler / fehlschlagender Test färbt CI rot (in Wegwerf-PR verifiziert).
  *Stand 2026-11-07:* lokal belegt — `bin/gate lint format` mit `print()`-Probe und Format-Probe → Exit 1,
  `bin/gate lint test` mit `XCTFail`-Probe → Exit 1, Fehlschlag im Summary. CI-Läufe sind aus der Agent-Session
  nicht lesbar; Abnahme auf dem Runner: [testing.md § CI](../engineering/testing.md#ci).
- [x] Release-Konfiguration wird in CI gebaut (`bin/gate release` im Job „Build, test, Release build“); TSan- und
  ASan-Job wöchentlich + manuell (`sanitizers.yml`), lokal grün (374 Tests, 0 Fehler).
- [x] Ein Skript `bin/check-doc-refs` prüft, dass in Markdown genannte `*.swift`-Dateien existieren; läuft in CI
  (`bin/gate docs`).
- [x] CI-Gate echt: kein `continue-on-error`, Tool-Versionen gepinnt (`tools/versions.env`, SHA-256), Xcode gepinnt,
  Shellcheck + actionlint, echte Reports aus `xcresult`, `bin/gate` = lokale Ein-Befehl-Variante
  ([ADR 0010](../decisions/0010-ci-gate-and-test-hermeticity.md)).
- [x] Testsuite deterministisch: Ursachen der Action-Flakes gemessen (gesperrter Bildschirm / fehlender Key-Fokus,
  App-Wechsel beliebiger Apps), hermetische Seams, Test-Host ohne AppDelegate und mit privater Defaults-Suite;
  10+ Läufe ohne Fehlschlag inkl. Sperre, CPU-Überlast, Chaos-App-Wechsel, laufender installierter App.
- [ ] Nutzer-Doku (`docs/user/`) mit Quick Start + Troubleshooting + Privacy; README verlinkt.
- [ ] CLAUDE.md/AGENTS.md korrigiert (und synchron).
