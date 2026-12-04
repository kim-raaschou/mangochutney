# Kernen som mangos kode: plan for ombygningen

Besluttet 15. november 2026: kernen skal være 1:1 med mango, også i opbygning, ikke kun i
adfærd. Gennemgangen (`docs/gennemgang/`) viste, at mange afvigelser kommer af, at vores kerne er
bygget anderledes end mangos. Denne plan bygger kernen om, så den læses som mangos kildekode.

## Princippet

- **Fil for fil.** Hver af mangos filer i `src/` får sin egen fil i `Sources/Mango`, i samme træ og
  med samme navn: `src/layout/arrange.c` → `Sources/Mango/layout/arrange.swift`,
  `src/manage/client.c` → `Sources/Mango/manage/client.swift`. Funktionerne står i samme
  rækkefølge, med mangos navne i lowerCamelCase og mangos trin.
- **Mangos typer.** `Arg`, `Client`, `Monitor`, `Pertag`, `MangoServer`, `ResizeOpts`,
  `TagScrollerState`, `ScrollerStackNode`, `DwindleNode` med mangos felter og betydning. Bl.a.:
  `geom` er boksen med kanten, `bw` er kantens bredde, og animationen er mangos
  `c->animation` (`current`, `pending`, `animainit_geom`, `action`, `duration`, `running`).
- **wlroots er porten.** Hvor mango kalder wlroots (scene-noder, `client_set_size`, seat, cursor),
  kalder kernen `system.…` (`WindowSystem`). Én mærket linje pr. sted.
- **Animationen i kernen.** Mangos `resize` sætter animationens tilstand, og `rendermon` →
  `client_draw_frame` → `client_animation_next_tick` flytter vinduet billede for billede. Porten
  kalder kernens `rendermon(m)` for hvert skærmbillede (display link) og flytter vinduet, når
  kernen beder om det. Portens `Animator` forsvinder.
- **Testene følger med.** Tests, der låser vores gamle adfærd, skrives om til mangos. `make test`
  er grøn ved slutningen af hvert trin. Live-test efter trin 2, 4 og 6.

## Trinene

| # | Mango | Vores nu | Hvad |
|---|---|---|---|
| 1 | `common/types.h`, `server.h`, `manage/client.h`, `manage/monitor.h` | `Engine/Client.swift`, `MangoServer.swift` | Typerne og felterne med mangos navne og betydning; `geom` med kant |
| 2 | `animation/client.c` (resize, pending state, next tick, draw frame), `animation/common.c`, `animation/tag.c` | `Engine/Animation.swift`, `Port/macOS/Animator.swift` | `resize` og animationen i kernen; porten kalder `rendermon` |
| 3 | `layout/arrange.c`, `layout/layout.h` (`layouts[]`) | `MangoServer.arrange`, `Layout/Layout.swift` | `arrange` som mangos; layouts kaldes via tabellen |
| 4 | `layout/horizontal.c`, `vertical.c`, `scroll.c`, `dwindle.c`, `overview.c` | `Layout/*` | Layouts, der kalder `resize` pr. klient; scroller- og dwindle-tilstand som mangos |
| 5 | `manage/client.c`, `monitor.c`, `misc.c`, `tab.c`, `layer.c` | `MangoServer.swift`, `Groups.swift`, `Tabs.swift` m.fl. | Klient- og skærmhåndtering |
| 6 | `dispatch/bind.c`, `config/binding_parse.c` (`parse_func_name`) | `Engine/Dispatch.swift` | Dispatcherne som mangos funktioner med `Arg` |
| 7 | `input/pointer.c`, `keyboard.c`, `trackpad.c` | `Engine/Input.swift`, `Keyboard.swift`, `Pointer.swift`, `LiveGestures.swift`, `DragTile.swift` | Input, inkl. mangos fokus ved indgang i en flade |
| 8 | `overview/overview.c`, `switcher/switcher.c`, `draw/*` | `OverviewMode.swift`, `SwitcherMode.swift`, `TitleMessageBar.swift`, `Tabs.swift` | Overview, switcher, bjælker |
| 9 | `config/*`, `ipc/ipc.c` | `Config/*`, `IPC/*` | Allerede tæt på; flyttes til mangos træ og rettes efter gennemgangen |
| 10 | – | `docs/afvigelser.md`, `docs/gennemgang/` | Afvigelserne opdateres; fundne afvigelser strøges (gjort 20. november) |

Rækkefølgen er nedefra: typerne først, fordi alt andet bruger dem. Trin 2–4 hænger sammen
(resize, arrange og layouts kalder hinanden) og live-testes samlet.

## Trin 2 i detaljer: animationen

Mangos model (`animation/client.c`):
- `resize(c, geo, opts)` sætter `c->geom` (med kant), `bw`, animationens `action`/`duration`,
  `animainit_geom`, kalder `client_set_size` (configure til den endelige størrelse uden kant) og
  `client_set_pending_state` → `client_commit` (`current = pending`, start animationen:
  `initial = animainit_geom`, `time_started`, `running`).
- Hvert skærmbillede: `rendermon(m)` → `client_draw_frame(c)` → `client_animation_next_tick(c)`:
  interpolerer `initial` → `current` med kurven, `wlr_scene_node_set_position` og
  `client_set_clip` (den synlige størrelse). Ved slut: `client_set_finish_geometry`.

Hos os:
- `client_set_size` → `system.clientSetSize(c, w, h)` (porten gemmer størrelsen, AX skriver den).
- `wlr_scene_node_set_position` + `client_set_clip` → `system.sceneNodeSetPosition(c, x, y)` og
  `system.clientSetClip(c, box)`: macOS kan ikke klippe et vindue, så porten sætter vinduets
  størrelse til den synlige boks (mærket i `docs/afvigelser.md`).
- `wlr_output_schedule_frame` → `system.scheduleFrame(m)`; portens display link kalder
  `server.rendermon(m)` og stopper, når `rendermon` ikke beder om flere billeder.
- Portens `Animator` (job-listen, kurverne) forsvinder; dens AX-kø (`WindowWriter`) bliver.

## Det, der ikke ændres

- Porten (`Port/macOS`) bliver ved med at gøre det, wlroots gør: AX, parkering af skjulte vinduer,
  rammer, faner og billeder tegnes stadig af porten. Den får nye kald over grænsen, hvor kernen nu
  gør mere selv (animationen).
- Udvidelserne (`Port/Extensions`) kobler sig stadig kun på via `PortHooks`.
- Det, macOS ikke kan, står stadig i `MangoCompat` og `docs/afvigelser.md`.

## Ved siden af: fullscreen på sin egen tag

1. december: F-tags (F1–F12 over `tag_num`) og dispatcherne `chutney_view_fullscreen` og
`chutney_toggle_fullscreen` er fjernet. Et vindue i macOS-fullscreen bliver på sine egne tags
(`chutney_fullscreen_tag`), mangos `togglefullscreen` er eneste toggle, og overview, jump og
tag-overview viser det som enhver anden klient. Ingen timere, ingen ændring i kernen.
