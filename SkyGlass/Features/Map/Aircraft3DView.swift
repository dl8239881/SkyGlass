import SwiftUI
import SceneKit
import UIKit

/// 3D view of a selected aircraft. The model is procedurally built from SceneKit primitives
/// (no bundled assets) and oriented from live data: heading from track, pitch from
/// vertical rate vs ground speed, bank from reported roll (or estimated from turn rate).
struct Aircraft3DScreen: View {
    let hex: String
    @Environment(AircraftStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var scene = PlaneScene()

    var body: some View {
        ZStack(alignment: .bottom) {
            AircraftSceneView(scene: scene)
                .ignoresSafeArea()
            if let a = store.aircraft[hex] {
                let att = PlaneAttitude(aircraft: a)
                HStack(spacing: 8) {
                    AttitudeReadout(title: "Heading", value: "\(Int(att.headingDeg.rounded()))°")
                    AttitudeReadout(title: "Pitch", value: String(format: "%.1f°", att.pitchDeg))
                    AttitudeReadout(title: "Bank", value: String(format: "%.1f°", att.bankDeg))
                    AttitudeReadout(title: "Alt", value: settings.units.altitude(a.altitudeFt, onGround: a.onGround))
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 28)
                .onAppear { scene.apply(att, color: UIColor(Color.altitude(a)), animated: false) }
                .onChange(of: a) { _, new in scene.apply(PlaneAttitude(aircraft: new), color: UIColor(Color.altitude(new)), animated: true) }
            }
        }
        .background(Color(red: 0.03, green: 0.05, blue: 0.12))
        .environment(\.colorScheme, .dark)
        .overlay(alignment: .topTrailing) {
            GlassIconButton(systemName: "xmark") { dismiss() }.padding()
        }
        .overlay(alignment: .topLeading) {
            Text("Drag to orbit · pinch to zoom")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.black.opacity(0.35), in: Capsule())
                .padding()
        }
    }
}

private struct AttitudeReadout: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white.opacity(0.62))
            Text(value)
                .font(.system(.callout, design: .rounded).weight(.semibold))
                .foregroundStyle(.white)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
    }
}

private struct AircraftSceneView: UIViewRepresentable {
    let scene: PlaneScene

    func makeCoordinator() -> Coordinator { Coordinator(scene: scene) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = scene.scene
        view.pointOfView = scene.cameraNode
        view.backgroundColor = UIColor(red: 0.03, green: 0.05, blue: 0.12, alpha: 1)
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.isPlaying = true
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        pan.delegate = context.coordinator
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if view.scene !== scene.scene { view.scene = scene.scene }
        if view.pointOfView !== scene.cameraNode { view.pointOfView = scene.cameraNode }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let scene: PlaneScene
        var panStart: (Float, Float)?
        var pinchStart: Float?
        init(scene: PlaneScene) { self.scene = scene }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            let translation = gesture.translation(in: gesture.view)
            if gesture.state == .began { panStart = (scene.orbitYaw, scene.orbitPitch) }
            let base = panStart ?? (scene.orbitYaw, scene.orbitPitch)
            scene.orbitYaw = base.0 - Float(translation.x) * 0.008
            scene.orbitPitch = min(1.15, max(-0.15, base.1 + Float(translation.y) * 0.006))
            scene.updateCamera()
        }

        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            if gesture.state == .began { pinchStart = scene.distance }
            let base = pinchStart ?? scene.distance
            scene.distance = min(36, max(7, base / Float(gesture.scale)))
            scene.updateCamera()
        }
    }
}

struct PlaneAttitude: Equatable {
    var headingDeg: Double
    var pitchDeg: Double
    var bankDeg: Double

    init(aircraft a: Aircraft) {
        headingDeg = a.directionDeg ?? 0
        if let vs = a.verticalRateFpm, let gs = a.groundSpeedKt, gs > 30 {
            // flight path angle = atan(vertical speed / ground speed); 1 kt = 101.27 ft/min
            pitchDeg = Geo.deg(atan(Double(vs) / (gs * 101.27)))
        } else {
            pitchDeg = 0
        }
        if let roll = a.rollDeg {
            bankDeg = roll
        } else if let rate = a.trackRateDegPerSec, let tas = a.trueAirspeedKt ?? a.groundSpeedKt {
            // coordinated turn: tan(bank) = V * omega / g
            let v = tas * 0.514444
            bankDeg = Geo.deg(atan(v * Geo.rad(rate) / 9.81))
        } else {
            bankDeg = 0
        }
        pitchDeg = max(-20, min(25, pitchDeg))
        bankDeg = max(-45, min(45, bankDeg))
    }
}

/// Low-poly airliner. Nose points along −Z, up is +Y, right is +X.
/// Heading, pitch and bank are nested so the rotation order is yaw, then pitch, then roll.
@MainActor
final class PlaneScene {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    var orbitYaw: Float = 0.85
    var orbitPitch: Float = 0.32
    var distance: Float = 16
    private let yawNode = SCNNode()
    private let pitchNode = SCNNode()
    private let rollNode = SCNNode()
    private let stripe = SCNMaterial()

    init() {
        scene.background.contents = Self.skyImage()
        let airframe = Self.airliner(stripe: stripe)
        rollNode.addChildNode(airframe)
        pitchNode.addChildNode(rollNode)
        yawNode.addChildNode(pitchNode)
        scene.rootNode.addChildNode(yawNode)

        let camera = SCNCamera()
        camera.fieldOfView = 32
        camera.zNear = 0.05
        camera.zFar = 200
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
        updateCamera()

        func lamp(_ type: SCNLight.LightType, intensity: CGFloat, euler: SCNVector3) {
            let node = SCNNode()
            node.light = SCNLight()
            node.light?.type = type
            node.light?.intensity = intensity
            node.light?.temperature = 6200
            node.eulerAngles = euler
            scene.rootNode.addChildNode(node)
        }
        lamp(.ambient, intensity: 280, euler: SCNVector3Zero)
        lamp(.directional, intensity: 900, euler: SCNVector3(-0.9, 0.5, 0))
        lamp(.directional, intensity: 280, euler: SCNVector3(0.4, -1.4, 0))
        lamp(.directional, intensity: 420, euler: SCNVector3(-0.2, 2.6, 0))
    }

    func updateCamera() {
        let pitch = orbitPitch
        let planar = distance * cos(pitch)
        cameraNode.position = SCNVector3(planar * sin(orbitYaw), distance * sin(pitch) + 0.35, planar * cos(orbitYaw))
        cameraNode.look(at: SCNVector3(0, 0.15, 0))
    }

    func apply(_ att: PlaneAttitude, color: UIColor, animated: Bool) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.8 : 0
        // Heading is clockwise from north. Positive SceneKit yaw is counter-clockwise when seen from above.
        yawNode.eulerAngles.y = Float(-Geo.rad(att.headingDeg))
        pitchNode.eulerAngles.x = Float(Geo.rad(att.pitchDeg))
        rollNode.eulerAngles.z = Float(-Geo.rad(att.bankDeg))
        stripe.diffuse.contents = color
        stripe.emission.contents = color.withAlphaComponent(0.35)
        SCNTransaction.commit()
    }

    /// Fuselage, swept wings, tailplane, fin and engines, each pivoted at its root.
    private static func airliner(stripe: SCNMaterial) -> SCNNode {
        let root = SCNNode()
        let skin = pbr(UIColor(red: 0.90, green: 0.92, blue: 0.95, alpha: 1), metal: 0.18, rough: 0.42)
        let dark = pbr(UIColor(white: 0.16, alpha: 1), metal: 0.4, rough: 0.35)
        let metal = pbr(UIColor(white: 0.55, alpha: 1), metal: 0.75, rough: 0.28)
        stripe.lightingModel = .physicallyBased
        stripe.metalness.contents = 0.25
        stripe.roughness.contents = 0.4

        // Capsule lies on Y. +90° about X sends +Y to −Z, so the nose cap points forward.
        let fuse = SCNNode(geometry: capsule(radius: 0.46, length: 6.6, material: skin))
        fuse.eulerAngles.x = .pi / 2
        root.addChildNode(fuse)

        let nose = SCNNode(geometry: cone(radius: 0.46, height: 1.35, material: skin))
        nose.eulerAngles.x = .pi / 2
        nose.position = SCNVector3(0, 0, -3.95)
        root.addChildNode(nose)

        let windows = SCNNode(geometry: box(0.5, 0.18, 2.4, 0.06, dark))
        windows.position = SCNVector3(0, 0.34, -1.7)
        root.addChildNode(windows)

        let cheat = SCNNode(geometry: box(0.08, 0.08, 5.4, 0.02, stripe))
        cheat.position = SCNVector3(0, 0.08, 0.1)
        root.addChildNode(cheat)

        root.addChildNode(wing(sign: 1, skin: skin, stripe: stripe))
        root.addChildNode(wing(sign: -1, skin: skin, stripe: stripe))

        let stab = SCNNode()
        stab.position = SCNVector3(0, 0.22, 3.15)
        stab.addChildNode(tailplane(sign: 1, material: skin))
        stab.addChildNode(tailplane(sign: -1, material: skin))
        root.addChildNode(stab)

        let fin = SCNNode(geometry: box(0.07, 1.35, 0.95, 0.02, stripe))
        fin.position = SCNVector3(0, 0.95, 3.2)
        fin.eulerAngles.x = -0.18
        root.addChildNode(fin)

        return root
    }

    /// `sign` is +1 for the right wing. Pivot is the root buried in the fuselage; sweep and dihedral rotate about that root.
    private static func wing(sign: Float, skin: SCNMaterial, stripe: SCNMaterial) -> SCNNode {
        let pivot = SCNNode()
        pivot.position = SCNVector3(sign * 0.28, -0.06, 0.15)
        // Right-hand yaw: negative yaw on the right wing (and positive on the left) sweeps the tip aft (+Z).
        pivot.eulerAngles = SCNVector3(0.04, sign * -0.42, sign * 0.09)

        let panel = SCNNode(geometry: box(3.7, 0.07, 1.05, 0.02, skin))
        panel.position = SCNVector3(sign * 1.85, 0, 0)
        pivot.addChildNode(panel)

        let winglet = SCNNode(geometry: box(0.08, 0.42, 0.28, 0.02, stripe))
        winglet.position = SCNVector3(sign * 3.65, 0.2, 0.05)
        winglet.eulerAngles.z = sign * -0.15
        pivot.addChildNode(winglet)

        let nacelle = SCNNode(geometry: capsule(radius: 0.2, length: 1.25, material: pbr(UIColor(white: 0.78, alpha: 1), metal: 0.55, rough: 0.32)))
        nacelle.eulerAngles.x = .pi / 2
        nacelle.position = SCNVector3(sign * 1.45, -0.32, 0.05)
        pivot.addChildNode(nacelle)

        let fan = SCNNode(geometry: cylinder(radius: 0.16, height: 0.06, material: pbr(UIColor(white: 0.25, alpha: 1), metal: 0.7, rough: 0.3)))
        fan.eulerAngles.x = .pi / 2
        fan.position = SCNVector3(sign * 1.45, -0.32, -0.58)
        pivot.addChildNode(fan)
        return pivot
    }

    private static func tailplane(sign: Float, material: SCNMaterial) -> SCNNode {
        let pivot = SCNNode()
        pivot.eulerAngles.y = sign * -0.35
        let panel = SCNNode(geometry: box(1.35, 0.045, 0.48, 0.015, material))
        panel.position = SCNVector3(sign * 0.72, 0, 0)
        pivot.addChildNode(panel)
        return pivot
    }

    private static func pbr(_ color: UIColor, metal: CGFloat, rough: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.metalness.contents = metal
        m.roughness.contents = rough
        return m
    }

    private static func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ chamfer: CGFloat, _ material: SCNMaterial) -> SCNGeometry {
        let g = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
        g.materials = [material]
        return g
    }

    private static func capsule(radius: CGFloat, length: CGFloat, material: SCNMaterial) -> SCNGeometry {
        let g = SCNCapsule(capRadius: radius, height: length)
        g.materials = [material]
        return g
    }

    private static func cone(radius: CGFloat, height: CGFloat, material: SCNMaterial) -> SCNGeometry {
        let g = SCNCone(topRadius: 0, bottomRadius: radius, height: height)
        g.materials = [material]
        return g
    }

    private static func cylinder(radius: CGFloat, height: CGFloat, material: SCNMaterial) -> SCNGeometry {
        let g = SCNCylinder(radius: radius, height: height)
        g.materials = [material]
        return g
    }

    private static func skyImage() -> UIImage {
        let size = CGSize(width: 16, height: 640)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let colors = [
                UIColor(red: 0.02, green: 0.04, blue: 0.10, alpha: 1).cgColor,
                UIColor(red: 0.07, green: 0.16, blue: 0.34, alpha: 1).cgColor,
                UIColor(red: 0.36, green: 0.28, blue: 0.32, alpha: 1).cgColor,
            ] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.62, 1])!
            ctx.cgContext.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size.height), options: [])
        }
    }
}
