import SwiftUI
import SceneKit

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
            LinearGradient(colors: [Color(red: 0.05, green: 0.1, blue: 0.25), Color(red: 0.35, green: 0.6, blue: 0.9)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            SceneView(scene: scene.scene, pointOfView: scene.cameraNode,
                      options: [.allowsCameraControl, .autoenablesDefaultLighting])
                .ignoresSafeArea()
                .background(Color.clear)
            if let a = store.aircraft[hex] {
                let att = PlaneAttitude(aircraft: a)
                GlassGroup {
                    HStack(spacing: 10) {
                        StatTile(title: "Heading", value: "\(Int(att.headingDeg))°")
                        StatTile(title: "Pitch", value: String(format: "%.1f°", att.pitchDeg))
                        StatTile(title: "Bank", value: String(format: "%.1f°", att.bankDeg))
                        StatTile(title: "Alt", value: settings.units.altitude(a.altitudeFt, onGround: a.onGround))
                    }
                    .padding()
                }
                .onAppear { scene.apply(att, color: UIColor(Color.altitude(a)), animated: false) }
                .onChange(of: a) { _, new in scene.apply(PlaneAttitude(aircraft: new), color: UIColor(Color.altitude(new)), animated: true) }
            }
        }
        .overlay(alignment: .topTrailing) {
            GlassIconButton(systemName: "xmark") { dismiss() }.padding()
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

/// Low-poly airliner built from primitives. Nose points along -Z.
@MainActor
final class PlaneScene {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    private let plane = SCNNode()
    private let body = SCNMaterial()

    init() {
        scene.background.contents = UIColor.clear
        body.diffuse.contents = UIColor.white
        body.metalness.contents = 0.4
        body.roughness.contents = 0.35
        body.lightingModel = .physicallyBased
        let accent = SCNMaterial()
        accent.diffuse.contents = UIColor.systemCyan
        accent.lightingModel = .physicallyBased

        let fuselage = SCNNode(geometry: SCNCapsule(capRadius: 0.32, height: 5))
        fuselage.geometry?.materials = [body]
        fuselage.eulerAngles.x = .pi / 2
        plane.addChildNode(fuselage)

        let wing = SCNNode(geometry: SCNBox(width: 5.6, height: 0.06, length: 0.9, chamferRadius: 0.03))
        wing.geometry?.materials = [body]
        wing.position = SCNVector3(0, -0.1, 0.1)
        plane.addChildNode(wing)

        let stab = SCNNode(geometry: SCNBox(width: 1.9, height: 0.05, length: 0.5, chamferRadius: 0.02))
        stab.geometry?.materials = [body]
        stab.position = SCNVector3(0, 0.05, 2.2)
        plane.addChildNode(stab)

        let fin = SCNNode(geometry: SCNBox(width: 0.06, height: 1.0, length: 0.7, chamferRadius: 0.02))
        fin.geometry?.materials = [accent]
        fin.position = SCNVector3(0, 0.55, 2.2)
        plane.addChildNode(fin)

        for x in [-1.2, 1.2] {
            let engine = SCNNode(geometry: SCNCylinder(radius: 0.17, height: 0.75))
            engine.geometry?.materials = [accent]
            engine.eulerAngles.x = .pi / 2
            engine.position = SCNVector3(Float(x), -0.33, -0.25)
            plane.addChildNode(engine)
        }
        scene.rootNode.addChildNode(plane)

        let camera = SCNCamera()
        camera.fieldOfView = 45
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(5.5, 3, 8)
        cameraNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 400
        scene.rootNode.addChildNode(ambient)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1200
        sun.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 4, 0)
        scene.rootNode.addChildNode(sun)
    }

    func apply(_ att: PlaneAttitude, color: UIColor, animated: Bool) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 1.0 : 0
        // Yaw about Y (heading clockwise from north -> negative rotation), pitch about X, bank about Z.
        plane.eulerAngles = SCNVector3(Float(Geo.rad(att.pitchDeg)),
                                       Float(-Geo.rad(att.headingDeg)),
                                       Float(-Geo.rad(att.bankDeg)))
        body.emission.contents = color.withAlphaComponent(0.15)
        SCNTransaction.commit()
    }
}
