import SwiftUI
import UIKit
import SceneKit
import AVFoundation
import QuartzCore
import Foundation
import Combine

// MARK: - ECHO (step 3 prototype, now with tongue-click input)
//
// One verb only: ping.
// Click your tongue (or tap) -> a sound wave expands from you in a
// dark 3D room -> each object glows as the wave reaches it -> the
// glow fades, the way an echo fades from memory.
// Drag to look around the room.
//
// Sound encodes three things (and only three):
//   distance  -> echo delay   (closer echoes return sooner)
//   direction -> stereo pan   (left object, left ear)
//   material  -> pitch        (wood low, metal bright, cloth soft)
//
// Material colors: wood = yellow, metal = blue, cloth = purple.
//
// Journey (about 3 minutes):
//   hook -> distance -> direction -> material -> dark room -> finale

// MARK: - Scene data

/// One object in the room. `kind` picks the furniture shape,
/// `position` is its center in meters (echo distance + stereo pan).
struct RoomObject {
    let kind: String
    let name: String
    let color: UIColor
    let pitch: Double          // material pitch in Hz
    let position: SCNVector3
}

/// Short helper so every vector below reads the same way.
func v3(_ x: Float, _ y: Float, _ z: Float) -> SCNVector3 {
    SCNVector3(x: x, y: y, z: z)
}

/// Where you stand in the room. The wave starts here.
let listenerPosition = v3(0, 1.4, 2.8)
/// Wave speed in meters per second (slowed down so you can watch it).
let waveSpeed: Float = 3.2

func distance(from a: SCNVector3, to b: SCNVector3) -> Float {
    let dx: Float = a.x - b.x
    let dy: Float = a.y - b.y
    let dz: Float = a.z - b.z
    return sqrtf(dx * dx + dy * dy + dz * dz)
}

// MARK: - Stages

/// One step of the journey: what to say, what is in the room,
/// and how many pings before the Next button appears.
struct Stage {
    let title: String
    let instruction: String
    let objects: [RoomObject]
    let pingsNeeded: Int
}

let wood = UIColor.systemYellow
let metal = UIColor.systemBlue
let cloth = UIColor.systemPurple

let stages: [Stage] = [
    // 0: hook - one chair appears out of the dark.
    Stage(title: "ECHO",
          instruction: "Click with your tongue, or tap",
          objects: [
            RoomObject(kind: "chair", name: "chair", color: wood, pitch: 520,
                       position: v3(-0.9, 0.6, -1.4)),
          ],
          pingsNeeded: 1),
    // 1: distance - two chairs, one near, one far.
    Stage(title: "Distance",
          instruction: "Closer echoes return sooner",
          objects: [
            RoomObject(kind: "chair", name: "near chair", color: wood, pitch: 520,
                       position: v3(-1.1, 0.6, 0.6)),
            RoomObject(kind: "chair", name: "far chair", color: wood, pitch: 520,
                       position: v3(0.9, 0.6, -4.2)),
          ],
          pingsNeeded: 2),
    // 2: direction - a door on each side.
    Stage(title: "Direction",
          instruction: "Listen: left ear, right ear",
          objects: [
            RoomObject(kind: "door", name: "left door", color: metal, pitch: 880,
                       position: v3(-2.6, 1.1, -3.4)),
            RoomObject(kind: "door", name: "right door", color: metal, pitch: 880,
                       position: v3(2.6, 1.1, -3.4)),
          ],
          pingsNeeded: 2),
    // 3: material - wood, metal, cloth sound different.
    Stage(title: "Material",
          instruction: "Wood is warm, metal is bright, cloth is soft",
          objects: [
            RoomObject(kind: "table", name: "wooden table", color: wood, pitch: 440,
                       position: v3(-1.9, 0.6, -2.2)),
            RoomObject(kind: "cabinet", name: "metal cabinet", color: metal, pitch: 990,
                       position: v3(0.2, 0.9, -3.4)),
            RoomObject(kind: "sofa", name: "cloth sofa", color: cloth, pitch: 330,
                       position: v3(2.0, 0.6, -1.8)),
          ],
          pingsNeeded: 2),
    // 4: dark room - use everything, find the door.
    Stage(title: "Dark room",
          instruction: "Find the door. Ping, listen, then choose a side",
          objects: [
            RoomObject(kind: "chair", name: "chair", color: wood, pitch: 520,
                       position: v3(-1.7, 0.6, -0.8)),
            RoomObject(kind: "table", name: "table", color: wood, pitch: 440,
                       position: v3(0.3, 0.6, -2.0)),
            RoomObject(kind: "sofa", name: "sofa", color: cloth, pitch: 330,
                       position: v3(-1.8, 0.6, -4.2)),
            RoomObject(kind: "door", name: "door", color: metal, pitch: 880,
                       position: v3(2.2, 1.1, -4.9)),
          ],
          pingsNeeded: 1),
    // 5: finale - the whole room, fully lit.
    Stage(title: "ECHO",
          instruction: "You didn't need eyes to find the door.",
          objects: [
            RoomObject(kind: "chair", name: "chair", color: wood, pitch: 520,
                       position: v3(-1.7, 0.6, -0.8)),
            RoomObject(kind: "table", name: "table", color: wood, pitch: 440,
                       position: v3(0.3, 0.6, -2.0)),
            RoomObject(kind: "sofa", name: "sofa", color: cloth, pitch: 330,
                       position: v3(-1.8, 0.6, -4.2)),
            RoomObject(kind: "door", name: "door", color: metal, pitch: 880,
                       position: v3(2.2, 1.1, -4.9)),
          ],
          pingsNeeded: 0),
]

// MARK: - Building the 3D room

/// Collects every material of one object so we can glow them together.
final class GlowGroup {
    var materials: [SCNMaterial] = []
    let color: UIColor
    let arrival: Double   // seconds after the ping when the wave arrives
    init(object: RoomObject) {
        color = object.color
        arrival = Double(distance(from: listenerPosition, to: object.position) / waveSpeed)
    }
}

final class EchoScene {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    let waveNode = SCNNode()
    private let waveMaterial = SCNMaterial()
    var glowGroups: [GlowGroup] = []
    /// Finale: everything stays lit, no fading.
    var fullyLit = false

    init(objects: [RoomObject]) {
        scene.background.contents = UIColor.black

        // Faint light so shapes have a hint of form even before glowing.
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 120
        ambient.light?.color = UIColor(white: 0.35, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        buildRoom()
        for object in objects {
            scene.rootNode.addChildNode(buildObject(object))
        }

        // The expanding wave: a wireframe sphere centered on you.
        let sphere = SCNSphere(radius: 1)
        waveMaterial.diffuse.contents = UIColor.white
        waveMaterial.emission.contents = UIColor.white
        waveMaterial.fillMode = .lines
        waveMaterial.transparency = 0
        sphere.materials = [waveMaterial]
        waveNode.geometry = sphere
        waveNode.position = listenerPosition
        waveNode.scale = v3(0.01, 0.01, 0.01)
        scene.rootNode.addChildNode(waveNode)

        // Camera.
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 55
        scene.rootNode.addChildNode(cameraNode)
        moveCamera(yaw: 0.35, pitch: 0.34)
    }

    /// Orbit the camera around the middle of the room.
    func moveCamera(yaw: Float, pitch: Float) {
        let target = v3(0, 1.0, -1.6)
        let radius: Float = 6.4
        cameraNode.position = v3(
            target.x + radius * sinf(yaw) * cosf(pitch),
            target.y + radius * sinf(pitch),
            target.z + radius * cosf(yaw) * cosf(pitch))
        cameraNode.look(at: target)
    }

    /// Called every frame: expand the wave, glow objects it has passed,
    /// fade the afterglow.
    func update(elapsed: Double) {
        let radius = Float(elapsed) * waveSpeed
        if radius < 9 {
            waveNode.scale = v3(radius, radius, radius)
            waveMaterial.transparency = CGFloat(max(0, 0.5 - elapsed * 0.22))
        } else {
            waveMaterial.transparency = 0
        }
        for group in glowGroups {
            let sinceArrival = elapsed - group.arrival
            var brightness: Double = sinceArrival < 0 ? 0.0 : exp(-sinceArrival * 0.45)
            if fullyLit && sinceArrival >= 0 { brightness = 1.0 }
            for material in group.materials {
                material.emission.contents =
                    group.color.withAlphaComponent(CGFloat(brightness))
            }
        }
    }

    // MARK: Room shell

    private func darkMaterial(_ white: CGFloat) -> SCNMaterial {
        let material = SCNMaterial()
        material.diffuse.contents = UIColor(white: white, alpha: 1)
        material.isDoubleSided = true
        return material
    }

    private func buildRoom() {
        // Floor.
        let floor = SCNNode(geometry: SCNPlane(width: 7.4, height: 9.4))
        floor.geometry?.materials = [darkMaterial(0.07)]
        floor.eulerAngles = v3(-Float.pi / 2, 0, 0)
        floor.position = v3(0, 0, -1.2)
        scene.rootNode.addChildNode(floor)

        // Back wall.
        let back = SCNNode(geometry: SCNPlane(width: 7.4, height: 3.4))
        back.geometry?.materials = [darkMaterial(0.05)]
        back.position = v3(0, 1.7, -5.2)
        scene.rootNode.addChildNode(back)

        // Side walls.
        let sides: [Float] = [-1, 1]
        for side in sides {
            let wall = SCNNode(geometry: SCNPlane(width: 9.4, height: 3.4))
            wall.geometry?.materials = [darkMaterial(0.04)]
            wall.eulerAngles = v3(0, side * Float.pi / 2, 0)
            wall.position = v3(side * 3.7, 1.7, -1.2)
            scene.rootNode.addChildNode(wall)
        }
    }

    // MARK: Furniture from simple shapes

    /// One box part of an object, registered for glowing.
    private func box(_ group: GlowGroup, color: UIColor,
                     _ w: CGFloat, _ h: CGFloat, _ d: CGFloat,
                     at position: SCNVector3) -> SCNNode {
        let geometry = SCNBox(width: w, height: h, length: d, chamferRadius: 0.02)
        let material = SCNMaterial()
        material.diffuse.contents = color.withAlphaComponent(0.25)
        material.emission.contents = color.withAlphaComponent(0)
        geometry.materials = [material]
        group.materials.append(material)
        let node = SCNNode(geometry: geometry)
        node.position = position
        return node
    }

    private func buildObject(_ object: RoomObject) -> SCNNode {
        let group = GlowGroup(object: object)
        glowGroups.append(group)
        let root = SCNNode()
        root.position = v3(object.position.x, 0, object.position.z)
        let c = object.color

        switch object.kind {
        case "chair":
            root.addChildNode(box(group, color: c, 0.5, 0.06, 0.5, at: v3(0, 0.48, 0)))       // seat
            root.addChildNode(box(group, color: c, 0.5, 0.62, 0.06, at: v3(0, 0.85, -0.24)))  // back
            let legXs: [Float] = [-0.21, 0.21]
            for x in legXs {
                for z in legXs {
                    root.addChildNode(box(group, color: c, 0.05, 0.48, 0.05, at: v3(x, 0.24, z)))
                }
            }
        case "table":
            root.addChildNode(box(group, color: c, 1.5, 0.07, 0.9, at: v3(0, 0.78, 0)))       // top
            let legXs: [Float] = [-0.66, 0.66]
            let legZs: [Float] = [-0.36, 0.36]
            for x in legXs {
                for z in legZs {
                    root.addChildNode(box(group, color: c, 0.07, 0.78, 0.07, at: v3(x, 0.39, z)))
                }
            }
        case "cabinet":
            root.addChildNode(box(group, color: c, 0.9, 1.8, 0.45, at: v3(0, 0.9, 0)))        // body
            root.addChildNode(box(group, color: c, 0.78, 0.7, 0.05, at: v3(0, 1.35, 0.24)))  // top door
            root.addChildNode(box(group, color: c, 0.78, 0.7, 0.05, at: v3(0, 0.5, 0.24)))   // bottom door
            root.addChildNode(box(group, color: c, 0.3, 0.04, 0.06, at: v3(0, 0.98, 0.28)))  // handle
        case "sofa":
            root.addChildNode(box(group, color: c, 1.9, 0.45, 0.85, at: v3(0, 0.32, 0)))      // base
            root.addChildNode(box(group, color: c, 1.9, 0.75, 0.22, at: v3(0, 0.75, -0.34))) // back
            root.addChildNode(box(group, color: c, 0.24, 0.35, 0.85, at: v3(-0.95, 0.62, 0))) // arms
            root.addChildNode(box(group, color: c, 0.24, 0.35, 0.85, at: v3(0.95, 0.62, 0)))
            root.addChildNode(box(group, color: c, 0.82, 0.16, 0.7, at: v3(-0.44, 0.6, 0.04))) // cushions
            root.addChildNode(box(group, color: c, 0.82, 0.16, 0.7, at: v3(0.44, 0.6, 0.04)))
        case "door":
            root.addChildNode(box(group, color: c, 1.06, 2.24, 0.1, at: v3(0, 1.12, 0)))      // frame
            root.addChildNode(box(group, color: c, 0.9, 2.08, 0.14, at: v3(0, 1.06, 0.02)))   // panel
            root.addChildNode(box(group, color: c, 0.62, 0.8, 0.16, at: v3(0, 1.55, 0.03)))  // inset
            root.addChildNode(box(group, color: c, 0.16, 0.05, 0.08, at: v3(0.34, 1.05, 0.12))) // handle
        default:
            break
        }
        return root
    }
}

// MARK: - Sound out (the echoes)

/// Synthesizes the ping and its echoes into one stereo buffer.
/// No audio files needed: every sound is a short sine burst with a
/// fading envelope, placed in time (distance) and stereo (direction).
final class Sonifier {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var started = false

    func ping(objects: [RoomObject]) {
        if !started {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: nil)
            // playAndRecord so the tongue-click microphone can listen
            // at the same time as the echoes play.
            try? AVAudioSession.sharedInstance().setCategory(
                .playAndRecord, mode: .default,
                options: [.defaultToSpeaker, .allowBluetooth])
            try? AVAudioSession.sharedInstance().setActive(true)
            try? engine.start()
            started = true
        }

        let sampleRate = 44100.0
        let duration = 2.4
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else { return }
        let left: UnsafeMutablePointer<Float> = channels[0]
        let right: UnsafeMutablePointer<Float> = channels[1]
        buffer.frameLength = frames

        // Add one fading sine burst to the buffer.
        func burst(at start: Double, freq: Double, pan: Double, volume: Double) {
            let startFrame = Int(start * sampleRate)
            let length = Int(0.4 * sampleRate)
            for i in 0..<length {
                let frame = startFrame + i
                guard frame < Int(frames) else { break }
                let t = Double(i) / sampleRate
                let envelope = exp(-t * 12)               // fade out fast
                let sample = Float(sin(2 * .pi * freq * t) * envelope * volume)
                left[frame] += sample * Float(1 - max(pan, 0))   // pan -1...1
                right[frame] += sample * Float(1 + min(pan, 0))
            }
        }

        // The ping itself: bright, centered, immediate.
        burst(at: 0, freq: 1400, pan: 0, volume: 0.5)

        // One echo per object: delay = distance, pan = direction, pitch = material.
        for object in objects {
            let meters = Double(distance(from: listenerPosition, to: object.position))
            burst(at: meters / Double(waveSpeed),
                  freq: object.pitch,
                  pan: Double(object.position.x) / 3.0,
                  volume: 0.55 / (0.6 + meters * 0.35))
        }

        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }
}

// MARK: - Sound in (your tongue click)

/// Listens to the microphone for a tongue click: a very short,
/// loud, high-frequency pulse. Detection is deliberately simple:
/// a buffer counts as a click when its peak is loud AND the signal
/// crosses zero often (high frequency), unlike voice or room noise.
/// A cooldown stops one click from firing twice, and we stay deaf
/// briefly after each ping so our own echoes cannot retrigger us.
/// Audio is analyzed on device only, never recorded or sent.
final class ClickDetector: ObservableObject {
    /// True when the microphone is live. False in the simulator or
    /// when permission is denied: the app then falls back to tap.
    @Published var isListening = false
    var onClick: (() -> Void)?

    private let engine = AVAudioEngine()
    private var lastClickTime: TimeInterval = 0
    private var deafUntil: TimeInterval = 0

    /// Call after every ping so the echoes do not trigger a new ping.
    func ignoreForAWhile() {
        deafUntil = CACurrentMediaTime() + 0.9
    }

    func start() {
        #if targetEnvironment(simulator)
        // No microphone in the simulator: tap is the input here.
        isListening = false
        return
        #else
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            guard let self = self, granted else { return }
            DispatchQueue.main.async { self.startEngine() }
        }
        #endif
    }

    private func startEngine() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default,
                                 options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return }

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.analyze(buffer)
        }
        do {
            try engine.start()
            isListening = true
        } catch {
            isListening = false
        }
    }

    private func analyze(_ buffer: AVAudioPCMBuffer) {
        let now = CACurrentMediaTime()
        guard now > deafUntil, now - lastClickTime > 0.8 else { return }
        guard let channels = buffer.floatChannelData else { return }
        let samples: UnsafeMutablePointer<Float> = channels[0]
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }

        var peak: Float = 0
        var crossings = 0
        var previous: Float = samples[0]
        for i in 0..<count {
            let sample = samples[i]
            let size = abs(sample)
            if size > peak { peak = size }
            if (previous < 0 && sample >= 0) || (previous >= 0 && sample < 0) {
                crossings += 1
            }
            previous = sample
        }
        let crossingRate = Double(crossings) / Double(count)

        // Tongue click: loud peak + lots of zero crossings.
        if peak > 0.30 && crossingRate > 0.10 {
            lastClickTime = now
            DispatchQueue.main.async { [weak self] in
                self?.onClick?()
            }
        }
    }
}

// MARK: - SceneKit view inside SwiftUI

struct EchoSceneView: UIViewRepresentable {
    let stageIndex: Int
    let pingCount: Int
    let yaw: Float
    let pitch: Float

    final class Coordinator: NSObject {
        var echoScene = EchoScene(objects: stages[0].objects)
        var currentStage = 0
        var pingStart: TimeInterval? = nil
        var pendingPing = false
        var lastPingCount = 0
        private var displayLink: CADisplayLink? = nil

        func start() {
            guard displayLink == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        /// Swap in the room for a new stage.
        func showStage(_ index: Int, in view: SCNView) {
            currentStage = index
            echoScene = EchoScene(objects: stages[index].objects)
            echoScene.fullyLit = (index == stages.count - 1)
            view.scene = echoScene.scene
            pingStart = nil
        }

        @objc func tick() {
            let time = CACurrentMediaTime()
            if pendingPing {
                pingStart = time
                pendingPing = false
            }
            guard let start = pingStart else { return }
            echoScene.update(elapsed: time - start)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.scene = context.coordinator.echoScene.scene
        view.backgroundColor = .black
        view.preferredFramesPerSecond = 60
        view.isPlaying = true
        context.coordinator.start()
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if stageIndex != context.coordinator.currentStage {
            context.coordinator.showStage(stageIndex, in: view)
        }
        context.coordinator.echoScene.moveCamera(yaw: yaw, pitch: pitch)
        if pingCount != context.coordinator.lastPingCount {
            context.coordinator.lastPingCount = pingCount
            context.coordinator.pendingPing = true
        }
    }
}

// MARK: - Main view

struct ContentView: View {
    @State private var stageIndex = 0
    @State private var pingCount = 0
    @State private var pingsThisStage = 0
    @State private var hint = ""
    @State private var yaw: Float = 0.35
    @State private var pitch: Float = 0.34
    @State private var dragStartYaw: Float = 0
    @State private var dragStartPitch: Float = 0
    @State private var isDragging = false
    @StateObject private var clickDetector = ClickDetector()
    private let sonifier = Sonifier()

    private var stage: Stage { stages[stageIndex] }
    private var isFinale: Bool { stageIndex == stages.count - 1 }
    private var isDarkRoom: Bool { stageIndex == stages.count - 2 }
    private var canContinue: Bool {
        !isFinale && !isDarkRoom && pingsThisStage >= stage.pingsNeeded
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            EchoSceneView(stageIndex: stageIndex, pingCount: pingCount,
                          yaw: yaw, pitch: pitch)
                .ignoresSafeArea()

            VStack {
                // Stage title + instruction.
                Text(stage.title)
                    .font(.headline)
                    .foregroundColor(Color.white.opacity(0.55))
                    .padding(.top, 24)
                Text(stage.instruction)
                    .font(.title3)
                    .foregroundColor(Color.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 4)
                if !hint.isEmpty {
                    Text(hint)
                        .font(.footnote)
                        .foregroundColor(Color.white.opacity(0.6))
                        .padding(.top, 4)
                }

                Spacer()

                // Bottom area changes per stage.
                if isFinale {
                    Text("Perception is a skill, not a sense.")
                        .font(.subheadline)
                        .foregroundColor(Color.white.opacity(0.75))
                    Text("A learning experience, not a navigation aid. It does not replace a cane or guide dog.")
                        .font(.caption2)
                        .foregroundColor(Color.white.opacity(0.4))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.top, 6)
                    Button("Play again") { goToStage(0) }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 14)
                } else if isDarkRoom && pingsThisStage >= 1 {
                    HStack(spacing: 16) {
                        Button("Door is left") { chooseDoor(left: true) }
                            .buttonStyle(.bordered)
                        Button("Door is right") { chooseDoor(left: false) }
                            .buttonStyle(.bordered)
                    }
                    .foregroundColor(.white)
                } else if canContinue {
                    Button("Next") { goToStage(stageIndex + 1) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Text(clickDetector.isListening
                         ? "Click with your tongue, or tap · Headphones recommended"
                         : "Tap anywhere · Headphones recommended")
                        .font(.footnote)
                        .foregroundColor(Color.white.opacity(0.45))
                }
                Spacer().frame(height: 70)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { ping() }
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    if !isDragging {
                        isDragging = true
                        dragStartYaw = yaw
                        dragStartPitch = pitch
                    }
                    yaw = dragStartYaw - Float(value.translation.width) * 0.005
                    pitch = min(Float(1.1), max(Float(0.05), dragStartPitch + Float(value.translation.height) * 0.005))
                }
                .onEnded { _ in isDragging = false }
        )
        .onAppear {
            // Tongue clicks ping too; tap always works as fallback.
            clickDetector.onClick = { ping() }
            clickDetector.start()
            // One automatic ping shortly after launch, so the first
            // screen already shows the 3D room appearing.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if pingCount == 0 { ping() }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let names = stage.objects.map { $0.name }.joined(separator: ", ")
        return "ECHO, \(stage.title). \(stage.instruction). In the room: \(names). Click with your tongue or tap to ping. Drag to look around."
    }

    private func ping() {
        pingCount += 1
        pingsThisStage += 1
        clickDetector.ignoreForAWhile()
        sonifier.ping(objects: stage.objects)
    }

    private func goToStage(_ index: Int) {
        stageIndex = index
        pingsThisStage = 0
        hint = ""
        // Arriving somewhere new: ping once so the room appears.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { ping() }
    }

    private func chooseDoor(left: Bool) {
        // The door stands on the right side of the dark room.
        if left {
            hint = "Not there. Ping again and listen for the bright metal echo."
            ping()
        } else {
            goToStage(stageIndex + 1)
        }
    }
}
