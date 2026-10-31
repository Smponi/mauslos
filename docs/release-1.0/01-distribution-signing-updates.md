# 01 · Distribution, Signing, Updates — P0

> read_when: Release-Pipeline, Codesigning, Notarisierung, Sparkle, Versionsnummern, Homebrew

## Problem

Mouseless ist eine Permission-App. Ihr wichtigster Vertrauensanker ist eine **stabile Code-Identität**.
Heute wird ad-hoc signiert. Folgen:

1. **TCC-Reset bei jedem Update.** Ad-hoc-Signaturen haben als Designated Requirement den cdhash. Jeder neue Build =
   neue Identität → Accessibility-Eintrag in System Settings passt nicht mehr. Toggle steht oft noch „an“, wirkt aber nicht.
   Nutzer muss Eintrag entfernen und neu hinzufügen. Für ein Tool, das man täglich nutzt: Frust-Garant.
2. **Gatekeeper.** Seit macOS 15 gibt es den Rechtsklick→Öffnen-Bypass nicht mehr; Nutzer müssen über
   System Settings → Datenschutz & Sicherheit → „Trotzdem öffnen“. Doku beschreibt noch den alten Weg.
3. **Hardened Runtime fehlt im Artefakt.** Build mit `CODE_SIGNING_ALLOWED=NO`, danach `codesign --force --deep --sign -`
   ohne `--options runtime` → `ENABLE_HARDENED_RUNTIME = YES` aus dem Projekt greift im ausgelieferten Bundle nicht.
4. **Kein Update-Mechanismus.** Sparkle ist dokumentiert, aber **nicht integriert** (kein Import, kein Package).
5. **Version wird nie gesetzt.** `MARKETING_VERSION = 1.0`, `CURRENT_PROJECT_VERSION = 1` fest; Release-Skript
   injiziert nichts aus dem Tag. Jeder Build meldet `1.0 (1)` → Sparkle-Vergleich unmöglich, Support-Diagnose blind.
6. **Bundle-ID `com.phil.mouseless`** ist persönlich. Spätere Änderung = TCC-Reset + Verlust aller UserDefaults.
   Jetzt final entscheiden.
7. **Produktname `mouseless.app`** (klein). Für Finder/Accessibility-Liste/Onboarding `Mouseless.app` bevorzugen.

## Belege

- [package-release.sh:44](../../scripts/release/package-release.sh) — `codesign --force --deep --sign -`
- [package-release.sh:25–33](../../scripts/release/package-release.sh) — `CODE_SIGNING_ALLOWED=NO`, keine Versionsinjektion
- [project.pbxproj:372](../../mouseless.xcodeproj/project.pbxproj) — `MARKETING_VERSION = 1.0`
- [RELEASING.md:73](../RELEASING.md) — veralteter Rechtsklick-Hinweis
- [RELEASING.md:127](../RELEASING.md) — „Mouseless uses Sparkle“ (nicht wahr)
- [release.yml](../../.github/workflows/release.yml) — Sparkle-Signatur nur als Text in Release-Notes, kein Appcast

## Umsetzung (Leitplanken, kein fertiger Code)

1. Apple Developer Program + „Developer ID Application“-Zertifikat. Signieren mit Hardened Runtime + Timestamp,
   kein `--deep` (Apple rät davon ab; verschachtelte Bundles einzeln von innen nach außen signieren).
   Billig-Alternative nur falls Developer ID unmöglich: selbstsigniertes, langlebiges Zertifikat mit stabiler DR
   (TCC bleibt über Updates erhalten; Gatekeeper-Friktion bleibt). Entscheidung dokumentieren.
2. Notarisierung via `notarytool` (App Store Connect API Key als CI-Secret), danach `stapler staple`.
   Danach `spctl -a -vv` und `codesign --verify --strict --deep` als CI-Assertions.
3. Version aus Tag: `MARKETING_VERSION=<tag ohne v>`, `CURRENT_PROJECT_VERSION=<monoton, z.B. git rev-list --count>`
   an xcodebuild übergeben. CI-Check: Info.plist des Artefakts == Tag.
4. Sparkle 2 via SPM. `SUFeedURL`, `SUPublicEDKey` in Info.plist. „Nach Updates suchen…“ im Menüleisten-Popover.
   Appcast-Generierung (`generate_appcast`) in der Release-Pipeline, Hosting z. B. GitHub Pages / Landing.
   Update-Installation muss laufende Drags/Event-Tap sauber quiescen (`MouselessRuntime.quiesceForTermination`).
5. Distribution als DMG (Drag-to-Applications-Layout) zusätzlich zum ZIP; reduziert App-Translocation-Fälle.
6. Homebrew: eigener Tap ok. Für `homebrew/cask` ist ein notarisiertes Artefakt faktisch Pflicht.
7. Bundle-ID + Produktname final festlegen, bevor ein öffentlicher Build mit Sparkle rausgeht.

## Akzeptanzkriterien

- [ ] `codesign -dv --verbose=4 Mouseless.app` zeigt Developer-ID-Authority, `flags=0x10000(runtime)`, Timestamp.
- [ ] `spctl -a -vv Mouseless.app` → `accepted, source=Notarized Developer ID`.
- [ ] Accessibility-Freigabe bleibt nach Update `0.9.x → 1.0.0` gültig (manuell verifiziert, Schritte in RELEASING.md).
- [ ] Sparkle findet, lädt, verifiziert (EdDSA) und installiert ein Update; App startet danach mit aktivem Tap.
- [ ] `CFBundleShortVersionString`/`CFBundleVersion` im Artefakt entsprechen dem Tag; CI bricht sonst ab.
- [ ] RELEASING.md beschreibt den echten Ablauf (inkl. macOS-15-Gatekeeper-Text für den Fallback-Fall).

## Nicht-Ziele

App Store (Sandbox bricht AX-IPC). Eigener Updater statt Sparkle.

## Tests / Verifikation

Skript-Lint (`shellcheck`) für `scripts/release/*.sh`. Manuelle Matrix: frischer User-Account, Update-Pfad, Quarantäne-Download via Safari.
