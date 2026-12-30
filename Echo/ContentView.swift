import SwiftUI
import AVFoundation

// MARK: - ECHO core prototype (step 3, low fidelity)
//
// One verb only: ping.
// Tap anywhere -> a ripple spreads from you (bottom center) ->
// objects light up as the ripple passes over them -> afterglow fades,
// the way an echo fades from memory.
//
// Sound encodes three things (and only three):
//   distance  -> echo delay   (closer echoes return sooner)
//   direction -> stereo pan   (left object, left ear)
//   material  -> pitch        (wood low, metal bright, cloth soft)

// MARK: - Scene data

/// One object in the dark room, drawn as simple line segments.
/// Coordinates are normalized: x and y both run 0...1 across the screen,
/// so the scene works on any screen size.
struct RoomObject {
    let name: String
    let color: Color          // material color: wood yellow, metal blue, cloth purple
    let pitch: Double         // material pitch in Hz
    let center: CGPoint       // normalized center, used for distance + pan
    let segments: [(CGPoint, CGPoint)]  // normalized line segments
}

/// The room: a wooden chair, a wooden table, a metal door, a cloth sofa.
let roomObjects: [RoomObject] = [
    RoomObject(
        name: "chair", color: .yellow, pitch: 520,
        center: CGPoint(x: 0.24, y: 0.55),
        segments: [
            // backrest
            (CGPoint(x: 0.17, y: 0.38), CGPoint(x: 0.17, y: 0.58)),
            (CGPoint(x: 0.17, y: 0.38), CGPoint(x: 0.29, y: 0.38)),
            (CGPoint(x: 0.29, y: 0.38), CGPoint(x: 0.29, y: 0.58)),
            (CGPoint(x: 0.17, y: 0.48), CGPoint(x: 0.29, y: 0.48)),
            // seat
            (CGPoint(x: 0.15, y: 0.58), CGPoint(x: 0.32, y: 0.58)),
            // legs
            (CGPoint(x: 0.17, y: 0.58), CGPoint(x: 0.17, y: 0.76)),
            (CGPoint(x: 0.30, y: 0.58), CGPoint(x: 0.30, y: 0.76)),
        ]),
    RoomObject(
        name: "table", color: .yellow, pitch: 440,
        center: CGPoint(x: 0.52, y: 0.66),
        segments: [
            // tabletop
            (CGPoint(x: 0.40, y: 0.60), CGPoint(x: 0.64, y: 0.60)),
            (CGPoint(x: 0.40, y: 0.60), CGPoint(x: 0.44, y: 0.55)),
            (CGPoint(x: 0.64, y: 0.60), CGPoint(x: 0.60, y: 0.55)),
            (CGPoint(x: 0.44, y: 0.55), CGPoint(x: 0.60, y: 0.55)),
            // legs
            (CGPoint(x: 0.42, y: 0.60), CGPoint(x: 0.42, y: 0.78)),
            (CGPoint(x: 0.62, y: 0.60), CGPoint(x: 0.62, y: 0.78)),
        ]),
    RoomObject(
        name: "door", color: .blue, pitch: 880,
        center: CGPoint(x: 0.83, y: 0.50),
        segments: [
            // door frame
            (CGPoint(x: 0.75, y: 0.28), CGPoint(x: 0.75, y: 0.78)),
            (CGPoint(x: 0.75, y: 0.28), CGPoint(x: 0.91, y: 0.28)),
            (CGPoint(x: 0.91, y: 0.28), CGPoint(x: 0.91, y: 0.78)),
            (CGPoint(x: 0.75, y: 0.78), CGPoint(x: 0.91, y: 0.78)),
            // inner panel + handle
            (CGPoint(x: 0.78, y: 0.33), CGPoint(x: 0.78, y: 0.73)),
            (CGPoint(x: 0.78, y: 0.33), CGPoint(x: 0.88, y: 0.33)),
            (CGPoint(x: 0.88, y: 0.33), CGPoint(x: 0.88, y: 0.73)),
            (CGPoint(x: 0.78, y: 0.73), CGPoint(x: 0.88, y: 0.73)),
            (CGPoint(x: 0.855, y: 0.53), CGPoint(x: 0.885, y: 0.53)),
        ]),
    RoomObject(
        name: "sofa", color: .purple, pitch: 330,
        center: CGPoint(x: 0.50, y: 0.32),
        segments: [
            // back + arms + seat
            (CGPoint(x: 0.38, y: 0.26), CGPoint(x: 0.62, y: 0.26)),
            (CGPoint(x: 0.38, y: 0.26), CGPoint(x: 0.38, y: 0.40)),
            (CGPoint(x: 0.62, y: 0.26), CGPoint(x: 0.62, y: 0.40)),
            (CGPoint(x: 0.36, y: 0.34), CGPoint(x: 0.64, y: 0.34)),
            (CGPoint(x: 0.36, y: 0.34), CGPoint(x: 0.36, y: 0.44)),
            (CGPoint(x: 0.64, y: 0.34), CGPoint(x: 0.64, y: 0.44)),
            (CGPoint(x: 0.36, y: 0.44), CGPoint(x: 0.64, y: 0.44)),
            (CGPoint(x: 0.50, y: 0.26), CGPoint(x: 0.50, y: 0.34)),
        ]),
]

// MARK: - Sound

/// Synthesizes the ping and its echoes into one stereo buffer.
/// No audio files needed: every sound is a short sine burst with a
/// fading envelope, placed in time (distance) and stereo (direction).
final class Sonifier {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var started = false

    func ping(objects: [RoomObject], from origin: CGPoint) {
        if !started {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: nil)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            try? engine.start()
            started = true
        }

        let sampleRate = 44100.0
        let duration = 1.8
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let left = buffer.floatChannelData?[0],
              let right = buffer.floatChannelData?[1] else { return }
        buffer.frameLength = frames

        // Add one fading sine burst to the buffer.
        func burst(at start: Double, freq: Double, pan: Double, volume: Double) {
            let startFrame = Int(start * sampleRate)
            let length = Int(0.35 * sampleRate)
            for i in 0..<length {
                let frame = startFrame + i
                guard frame < Int(frames) else { break }
                let t = Double(i) / sampleRate
                let envelope = exp(-t * 14)               // fade out fast
                let sample = Float(sin(2 * .pi * freq * t) * envelope * volume)
                left[frame] += sample * Float(1 - max(pan, 0))   // pan -1...1
                right[frame] += sample * Float(1 + min(pan, 0))
            }
        }

        // The ping itself: bright, centered, immediate.
        burst(at: 0, freq: 1400, pan: 0, volume: 0.5)

        // One echo per object: delay = distance, pan = direction, pitch = material.
        for object in objects {
            let dx = object.center.x - origin.x
            let dy = object.center.y - origin.y
            let distance = sqrt(dx * dx + dy * dy)        // 0...~1.2 normalized
            burst(at: 0.12 + distance * 0.55,
                  freq: object.pitch,
                  pan: Double(dx) * 1.6,
                  volume: 0.45 / (0.4 + distance))
        }

        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }
}

// MARK: - View

struct ContentView: View {
    @State private var pingStart: Date? = nil
    @State private var hasTapped = false
    private let sonifier = Sonifier()

    /// You stand at the bottom center of the room.
    private let origin = CGPoint(x: 0.5, y: 0.92)
    /// Ripple speed in normalized units per second.
    private let rippleSpeed = 0.45

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Redraw every frame so the ripple and afterglow animate.
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    draw(context: context, size: size, now: timeline.date)
                }
            }

            VStack {
                Spacer()
                if !hasTapped {
                    Text("Tap anywhere")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Headphones recommended")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.top, 4)
                }
                Spacer().frame(height: 90)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { ping(userInitiated: true) }
        .onAppear {
            // One automatic ping shortly after launch, so the first
            // screen already shows the room appearing.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if !hasTapped { ping(userInitiated: false) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ECHO. Tap anywhere to send a ping and hear the room: a chair, a table, a door, and a sofa.")
        .accessibilityAddTraits(.isButton)
    }

    private func ping(userInitiated: Bool) {
        if userInitiated { hasTapped = true }
        pingStart = Date()
        sonifier.ping(objects: roomObjects, from: origin)
    }

    /// How brightly an object glows right now:
    /// dark before the ripple reaches it, bright as it passes,
    /// then a fading afterglow.
    private func glow(for object: RoomObject, now: Date) -> Double {
        guard let start = pingStart else { return 0 }
        let dx = object.center.x - origin.x
        let dy = object.center.y - origin.y
        let distance = sqrt(dx * dx + dy * dy)
        let arrival = distance / rippleSpeed          // when the ripple gets there
        let elapsed = now.timeIntervalSince(start)
        guard elapsed >= arrival else { return 0 }
        return exp(-(elapsed - arrival) * 0.9)        // afterglow decay
    }

    private func draw(context: GraphicsContext, size: CGSize, now: Date) {
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x * size.width, y: p.y * size.height)
        }

        // The expanding ripple ring.
        if let start = pingStart {
            let radius = now.timeIntervalSince(start) * rippleSpeed
            if radius < 1.4 {
                let center = point(origin)
                let r = radius * size.width
                let ring = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r,
                                                  width: r * 2, height: r * 2))
                context.stroke(ring,
                               with: .color(.white.opacity(max(0, 0.35 - radius * 0.22))),
                               lineWidth: 1.5)
            }
        }

        // Room objects as glowing line outlines.
        for object in roomObjects {
            let brightness = glow(for: object, now: now)
            guard brightness > 0.01 else { continue }
            var path = Path()
            for (a, b) in object.segments {
                path.move(to: point(a))
                path.addLine(to: point(b))
            }
            // Soft halo first, then the crisp line on top.
            context.stroke(path, with: .color(object.color.opacity(brightness * 0.35)),
                           lineWidth: 7)
            context.stroke(path, with: .color(object.color.opacity(brightness)),
                           lineWidth: 2.5)
        }

        // You: a small dot at the bottom center.
        let you = point(origin)
        context.fill(Path(ellipseIn: CGRect(x: you.x - 4, y: you.y - 4, width: 8, height: 8)),
                     with: .color(.white.opacity(0.8)))
    }
}

#Preview {
    ContentView()
}
