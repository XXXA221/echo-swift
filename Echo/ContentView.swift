import SwiftUI
import UIKit
import SceneKit
import AVFoundation
import QuartzCore
import Foundation

// MARK: - ECHO core prototype, 3D version (step 3, low fidelity)
//
// One verb only: ping.
// You stand in a dark 3D room. Tap anywhere -> a sound wave expands
// from you as a sphere -> each object glows as the wave reaches it ->
// the glow fades, the way an echo fades from memory.
// Drag to look around the room.
//
// Sound encodes three things (and only three):
//   distance  -> echo delay   (closer echoes return sooner)
//   direction -> stereo pan   (left object, left ear)
//   material  -> pitch        (wood low, metal bright, cloth soft)
//
// Material colors: wood = yellow, metal = blue, cloth = purple.

// MARK: - Scene data

/// One object in the room. `position` is its center in meters,
/// used for the echo distance and stereo pan.
struct RoomObject {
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

let roomObjects: [RoomObject] = [
    RoomObject(name: "chair", color: .systemYellow, pitch: 520,
               position: v3(-1.7, 0.6, -0.8)),
    RoomObject(name: "table", color: .systemYellow, pitch: 440,
               position: v3(0.3, 0.6, -2.0)),
    RoomObject(name: "sofa", color: .systemPurple, pitch: 330,
               position: v3(-1.8, 0.6, -4.2)),
    RoomObject(name: "door", color: .systemBlue, pitch: 880,
               position: v3(2.2, 1.1, -4.9)),
]

func distance(from a: SCNVector3, to b: SCNVector3) -> Float {
    let dx: Float = a.x - b.x
    let dy: Float = a.y - b.y
    let dz: Float = a.z - b.z
    return sqrtf(dx * dx + dy * dy + dz * dz)
}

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

    init() {
        scene.background.contents = UIColor.black

        // Faint light so shapes have a hint of form even before glowing.
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 120
        ambient.light?.color = UIColor(white: 0.35, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        buildRoom()
        for object in roomObjects {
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
            let brightness: Double = sinceArrival < 0 ? 0.0 : exp(-sinceArrival * 0.45)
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

        switch object.name {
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

// MARK: - Sound

/// Synthesizes the ping and its echoes into one stereo buffer.
/// No audio files needed: every sound is a short sine burst with a
/// fading envelope, placed in time (distance) and stereo (direction).
final class Sonifier {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var started = false

    func ping() {
        if !started {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: nil)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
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
        for object in roomObjects {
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

// MARK: - SceneKit view inside SwiftUI

struct EchoSceneView: UIViewRepresentable {
    let pingCount: Int
    let yaw: Float
    let pitch: Float

    final class Coordinator: NSObject {
        let echoScene = EchoScene()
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
        context.coordinator.echoScene.moveCamera(yaw: yaw, pitch: pitch)
        if pingCount != context.coordinator.lastPingCount {
            context.coordinator.lastPingCount = pingCount
            context.coordinator.pendingPing = true
        }
    }
}

// MARK: - Main view

struct ContentView: View {
    @State private var pingCount = 0
    @State private var hasTapped = false
    @State private var yaw: Float = 0.35
    @State private var pitch: Float = 0.34
    @State private var dragStartYaw: Float = 0
    @State private var dragStartPitch: Float = 0
    @State private var isDragging = false
    private let sonifier = Sonifier()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            EchoSceneView(pingCount: pingCount, yaw: yaw, pitch: pitch)
                .ignoresSafeArea()

            VStack {
                Spacer()
                if !hasTapped {
                    Text("Tap anywhere")
                        .font(.title3)
                        .foregroundColor(Color.white.opacity(0.85))
                    Text("Headphones recommended · Drag to look around")
                        .font(.footnote)
                        .foregroundColor(Color.white.opacity(0.45))
                        .padding(.top, 4)
                }
                Spacer().frame(height: 90)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { ping(userInitiated: true) }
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
            // One automatic ping shortly after launch, so the first
            // screen already shows the 3D room appearing.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if !hasTapped { ping(userInitiated: false) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ECHO. Tap anywhere to send a ping and hear the room: a chair, a table, a sofa, and a door. Drag to look around.")
        .accessibilityAddTraits(.isButton)
    }

    private func ping(userInitiated: Bool) {
        if userInitiated { hasTapped = true }
        pingCount += 1
        sonifier.ping()
    }
}
