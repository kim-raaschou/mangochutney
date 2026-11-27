# Glossary

The port's own words (`Sources/Port`). Mango's words are mango's: its names in its source are the
answer (CLAUDE.md, "Mango's names").

**Placement** — a window's place as the port holds it: where the macOS window stands (`frame`), whether
it is parked, what the port wrote to its app and what the app answered. Only `Placement.swift` changes
it; the rest of the port tells it what happened (`wentAway`, `cameBack`, `reacquired`, `placedAgain`,
`shownByMacOS`, `forgetPlacement`, `windowStands`) and asks it where the border stands (`showsBorder`,
`lag`, `onEdgePlate`).

**Parked** — a window out of sight in a corner of its monitor: the port's stand-in for mango's disabled
scene node, since macOS cannot hide another app's window. A window parked because its clipped part would
land on another monitor has an *edge plate* (a still of the part mango shows).

**Echo** — the app's notification of a move or resize that is its answer to the port's own write, not the
user's. For a while after each write (the *echo window*, `EchoTime`) the app's moves are taken as echoes.

**Frame intake** (`FrameIntake.swift`) — where the frames the port observes of a window as it moves come
in (the app's notification, a poll during a drag, a read after a write or a park) and go to the step that
takes them. It keeps the echo windows on the port's clock and tells the watcher to drop the same echoes at
their source. The frames macOS gives when a window comes back go to Placement directly.
