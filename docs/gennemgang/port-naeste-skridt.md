# Portens gennemgang: åbne fund og næste skridt

Gennemgang af `Sources/Port` og `Sources/MangoApp`, linje for linje, 4.–5. december 2026, oven på
commit `9ad52d1`. Linjenumrene gælder træet efter oprydningen fra samme gennemgang.

Oprydningen selv (død kode, ubrugte parametre, samlede gentagelser, 35 filer) ændrer ikke adfærd og
står ikke her. Her står det, der **ikke** blev rettet, og hvorfor.

Status: `åben` indtil punktet er rettet eller afvist; skriv dato og commit ved punktet, når det lukkes.

## A. Kan rettes uden ændret adfærd (næste oprydning)

| # | Fund | Hvor | Forslag | Status |
|---|---|---|---|---|
| A1 | `HotkeyMatcher` som instans (`bindings`, `mode`, `match`) bruges kun af tests; produktionen bruger kun `HotkeyMatcher.modifier(forKeyCode:)` | `Sources/Port/macOS/EventTap.swift:186`; tests: `EngineHotkeyTests`, `EngineInputRouterTests` | Flyt instansdelen til testene (eller lad testene kalde `Keyboard.keyboardCheckKeybinding` direkte); behold den statiske funktion | lukket 2026-12-05: instansen flyttet til `Tests/PortTests/HotkeyMatcher.swift`; `modifier(forKeyCode:)` står i `InputRouter` |
| A2 | `KeyNames.name(forKeyCode:)` bruges kun af tests (4 kald); med den måske også `KeySyms.namedKeyReverse`, `ansiUSReverse` og `LayoutTable.reverse` | `Sources/Port/macOS/KeyNames.swift:8` | Tjek om omvendt-tabellerne bruges andre steder; flyt eller fjern | lukket 2026-12-05: `name(forKeyCode:)` og `namedKeyReverse` fjernet; `ansiUSReverse` og `LayoutTable.reverse` bruges af `KeySyms.keysym` |
| A3 | Reglen "på én tile kun det viste vindue" står to steder | `Sources/Port/Extensions/FitLayout.swift:45` (`shown`), `Sources/Port/Extensions/MenuBarStatus.swift:60` (`overlaps`) | Én funktion, der tager de tiled vinduer; `overlaps` filtrerer på tag-bit først | lukket 2026-12-05: `FitLayout.shown(_:sel:)` |
| A4 | Listen over master-layouts står to steder | `Sources/MangoApp/LayoutPanel.swift:370` (`LayoutKind.usesMaster`), `Sources/Port/Extensions/HotkeysModel.swift:422` (`masterLayouts`) | Én kilde i porten (`LayoutKind.usesMaster`), brugt begge steder | lukket 2026-12-05: `LayoutKind.usesMaster` i `HotkeysModel.swift` |
| A5 | Ikonstørrelsen `min(64, 40 % af bredde, 40 % af højde)` står tre steder | `EdgePlates.swift:71`, `OverviewOverlay.swift:129`, `SwitcherPanel.swift:103` | Én hjælper ved `OverlayWindow` | lukket 2026-12-05: `OverlayWindow.iconSide` |
| A6 | `saveMenuChoice(key, value)` har en generel signatur, men sammenligner kun med Hyper-tasten | `Sources/MangoApp/main.swift:419` | Gør signaturen lige så snæver som kroppen, eller kroppen generel | lukket 2026-12-05: snævret ind: `saveHyperKey` |
| A7 | Omkring 200 linjers tegning af statuslinjen ligger i `main.swift` | `Sources/MangoApp/main.swift` | Egen fil i `MangoApp` | lukket 2026-12-05: `Sources/MangoApp/StatusImages.swift` |
| A8 | De gamle navne tjekkes stadig | `Sources/Port/mmsg/Service.swift:6,74,75` (`oldLabel`), `Sources/MangoApp/main.swift:549` (`dev.mango.wm`) | Fjernes, når ingen installation længere har den gamle LaunchAgent; brugeren afgør hvornår | åben |

## B. Ændrer adfærd: kræver måling eller afprøvning

| # | Fund | Hvor | Hvad der skal til | Status |
|---|---|---|---|---|
| B1 | Hver app-aktivering, hvert venstre museknap-slip og hver oplåsning beder **alle** apps om deres vinduesliste (`refreshAll(recheckRejected: true)`). Mulig kilde til lag; ikke målt | `Sources/Port/macOS/AppWatcher.swift:477,500,520`; `HostSystem.swift:113,137` | Mål først (tid pr. kald, antal pr. minut i almindelig brug). Derefter: kun den aktiverede app, eller kun ved de hændelser, der kan give nye vinduer | åben: ikke målt. Kaldet vækker kun hver apps egen tråd (uden for hovedtråden); lag-målingen blev lukket 2026-12-04 uden fund i porten |
| B2 | `caughtUp`-blokken i `refreshAll` registrerer kørende apps én gang efter første kald; ser overflødig ud ved siden af registreringen ved start og ved aktivering | `Sources/Port/macOS/AppWatcher.swift:445,615` | Find hvilket tilfælde den dækker (apps startet mellem opstart og første refresh?); fjern kun hvis ingen | beholdt 2026-12-05: dækker en app, der kørte ved opstart, men endnu ikke var `.regular` (`register` springer den over) og ikke aktiveres siden |
| B3 | `makeKeyAndOrderFront` kaldes to gange i `HotkeysPalette.show`, før og efter aktiveringen | `Sources/Port/Extensions/Hotkeys.swift:73,76` | Prøves på skærmen: tager panelet tasterne med kun det ene kald? Kan være med vilje | åben: skal prøves på skærmen |
| B4 | Seks paneler sætter hver deres næsten ens `NSWindow`/`NSPanel` op ved siden af `OverlayWindow.make` | `Borders.swift:84`, `TabBars.swift:87`, `EdgePlates.swift:19`, `JumpLabel.swift:91`, `DropAreaView.swift:9`, `SpecialDimView.swift:9` | Kan samles, men de afviger i niveau, `collectionBehavior` og mus; hver forskel skal bevares eller begrundes | lukket 2026-12-05 for fem af seks: `OverlayWindow.make(mouse:behavior:)` og `makePanel`; `JumpLabel` står tilbage (har skygge og standard-animation, som en samling ville ændre) |

## C. Brugerens beslutning

| # | Fund | Hvor | Spørgsmål | Status |
|---|---|---|---|---|
| C1 | `WindowClassifier` har omkring 30 navngivne apps (`KnownBundleId`), AeroSpaces heuristik kopieret 1:1. Listet i `docs/afvigelser.md`, men strider mod "ingen særtilfælde" | `Sources/Port/macOS/WindowClassifier.swift:20` | Beholdes som den er (kendt afvigelse), eller erstattes af en generel regel? | åben |

## D. Ikke gennemgået

- `Sources/Boundary` (grænsens erklæringer: `Scene`, `WindowSystem`, `InputState`, `Decorations`, `SeatInput`, `ConfigPort`, `InputDevice`, `WlrLog`, …).
- `Sources/Port/Extensions/LayoutPalette.swift`: brugerens fil, ikke læst i denne runde.
- `Sources/Port/macOS/MangoCompat.swift` og `KeySyms.swift`: tabeller, kun skimmet.

## E. Andet åbent fra samme forløb

- GWT Development Mode-vinduets ramme ("hjørnerne passer ikke"): ingen målbar forskel fundet
  (hjørneradius 16 som andre vinduer); venter på et nærbillede af ét hjørne.
- Lag-målingen: vagten på hovedtråden er fjernet (`5dd6260`); B1 er det eneste nye spor.
