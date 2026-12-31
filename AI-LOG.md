# AI assistance log

Kept from day one for the Swift Student Challenge disclosure rule:
AI tools may assist with specific tasks if fully disclosed, the
written answers must be the entrant's own, and the entrant must
understand the app.

## 2026-12-30 — core prototype (step 3 of the design process)

- Concept, positioning, and design decisions: the entrant
  (chose ECHO over other candidates; proposed the AR / blind-user
  angle; approved the step-by-step design process).
- Research assistance (Muse): echolocation science, existing
  products, prior winning entries, safety-claim boundaries,
  summarized in the design notes.
- Code assistance (Muse): wrote the first low-fidelity SwiftUI
  prototype in this repository (Canvas ripple reveal, synthesized
  ping/echo audio with distance + direction encoding), adapted the
  Xcode project and CI workflow from the earlier cloud-build check,
  and ran the cloud build verification.
- To do by the entrant: read and understand every file, change at
  least the scene layout and sound parameters by hand, run user
  interviews, and write all submission answers personally.

## 2026-12-30 — 3D version

- Design change by the entrant: the room must be real 3D, not flat
  2D line art ("it should be three-dimensional").
- Code assistance (Muse): rewrote the prototype with SceneKit —
  a dark 3D room, furniture built from simple boxes, an expanding
  wireframe wave sphere, objects glowing as the wave reaches them,
  drag to orbit the camera. Sound encoding unchanged.
- Fix attempt (Muse): first 3D cloud build failed at compile
  (exit 65, log not visible without sign-in). Replaced the SceneKit
  render delegate with CADisplayLink, glow via emission color alpha
  instead of emission intensity, labeled vector construction.

- 2026-12-30: retrigger cloud build after runner allocation failure (infrastructure, not code).
- 2026-12-30: retrigger again after Run #4 runner allocation failure (infrastructure, not code).
- 2026-12-31: retrigger cloud build after repeated runner allocation failures (infrastructure, not code).
- 2026-12-31: code review fix (Muse): explicit QuartzCore/Foundation
  imports, whole-vector eulerAngles, typed loop arrays, no tuple
  @State, explicit audio channel pointers, foregroundColor.
  Defensive fixes after macos-latest compile failure (exit 65).
- 2026-12-31: compile fix (Muse): SCNBox parameter is `length:`,
  not `depth:` (ContentView.swift:188).

## 2026-12-31 — tongue-click input + full journey

- Design idea from the entrant's question "can this really train
  anyone, is there a more innovative way": agreed to make the
  user's own tongue click the ping, like real echolocation.
- Code assistance (Muse): microphone click detection with
  AVAudioEngine (loud peak + high zero-crossing rate, cooldown,
  deaf period after each ping so echoes cannot retrigger; tap
  fallback, simulator falls back automatically), microphone
  permission text, and the full stage journey (hook, distance,
  direction, material, dark-room find-the-door, finale with
  safety disclaimer) reusing the 3D room.
