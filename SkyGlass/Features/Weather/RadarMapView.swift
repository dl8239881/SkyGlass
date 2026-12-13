import SwiftUI
import MapKit

/// Full-screen animated precipitation radar using RainViewer public tiles.
/// SwiftUI Map has no tile-overlay support, so this uses MKMapView + MKTileOverlay.
struct RadarScreen: View {
    let center: CLLocationCoordinate2D
    @Environment(\.dismiss) private var dismiss
    @Environment(AircraftStore.self) private var store
    @State private var maps: RainViewerMaps?
    @State private var frameIndex = 0
    @State private var playing = true
    @State private var error: String?

    var body: some View {
        ZStack(alignment: .bottom) {
            RadarMapView(center: center, template: currentTemplate, aircraft: store.visible)
                .ignoresSafeArea()
            if let maps, !maps.frames.isEmpty {
                let frame = maps.frames[min(frameIndex, maps.frames.count - 1)]
                HStack(spacing: 12) {
                    Button { playing.toggle() } label: { Image(systemName: playing ? "pause.fill" : "play.fill") }
                        .glassButton()
                    Slider(value: Binding(get: { Double(frameIndex) }, set: { frameIndex = Int($0); playing = false }),
                           in: 0...Double(max(maps.frames.count - 1, 1)), step: 1)
                    Text(frame.date.formatted(date: .omitted, time: .shortened)).monospacedDigit().font(.subheadline.weight(.semibold))
                }
                .padding(14)
                .glassCard()
                .padding()
            } else if let error {
                Text(error).padding().glassCapsule(tint: .orange).padding()
            }
        }
        .overlay(alignment: .topTrailing) { GlassIconButton(systemName: "xmark") { dismiss() }.padding() }
        .overlay(alignment: .topLeading) {
            Text("Radar © RainViewer").font(.caption2).padding(8).glassCapsule().padding()
        }
        .task {
            do {
                let m = try await HTTPClient.shared.get(RainViewerMaps.self, from: RainViewerMaps.url)
                maps = m
                frameIndex = max(0, m.radar.past.count - 1)
            } catch {
                self.error = "Radar unavailable"
            }
        }
        .task(id: playing) {
            while playing, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(700))
                if let n = maps?.frames.count, n > 0 { frameIndex = (frameIndex + 1) % n }
            }
        }
    }

    private var currentTemplate: String? {
        guard let maps, !maps.frames.isEmpty else { return nil }
        return maps.tileTemplate(for: maps.frames[min(frameIndex, maps.frames.count - 1)])
    }
}

struct RadarMapView: UIViewRepresentable {
    let center: CLLocationCoordinate2D
    let template: String?
    let aircraft: [Aircraft]

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        map.showsUserLocation = true
        map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: 600_000, longitudinalMeters: 600_000), animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        if template != c.currentTemplate {
            c.currentTemplate = template
            let old = map.overlays.compactMap { $0 as? RainViewerOverlay }
            if let template {
                let overlay = RainViewerOverlay(template: template)
                map.addOverlay(overlay, level: .aboveLabels)
            }
            // Remove previous frame after the new one is added to avoid flicker.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { map.removeOverlays(old) }
        }
        // Lightweight aircraft dots on the radar
        let existing = map.annotations.compactMap { $0 as? MKPointAnnotation }
        map.removeAnnotations(existing)
        map.addAnnotations(aircraft.prefix(150).compactMap { a in
            guard let p = a.position else { return nil }
            let ann = MKPointAnnotation()
            ann.coordinate = p.coordinate
            ann.title = a.displayCallsign
            return ann
        })
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var currentTemplate: String?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tile = overlay as? MKTileOverlay {
                let r = MKTileOverlayRenderer(tileOverlay: tile)
                r.alpha = 0.7
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard annotation is MKPointAnnotation else { return nil }
            let v = mapView.dequeueReusableAnnotationView(withIdentifier: "ac") ?? MKAnnotationView(annotation: annotation, reuseIdentifier: "ac")
            v.annotation = annotation
            v.image = UIImage(systemName: "airplane.circle.fill")?.withTintColor(.white, renderingMode: .alwaysOriginal)
            v.canShowCallout = true
            return v
        }
    }
}

/// RainViewer tile overlay. Native radar tiles are only served up to a limited zoom, so
/// deeper zoom levels are synthesised by cropping and upscaling the parent tile.
final class RainViewerOverlay: MKTileOverlay {
    static let maxNativeZoom = 7
    private let rvTemplate: String

    init(template: String) {
        self.rvTemplate = template
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: 256, height: 256)
        canReplaceMapContent = false
        minimumZ = 1
        maximumZ = 18
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let z = path.z, nz = min(path.z, Self.maxNativeZoom)
        let shift = z - nz
        let px = path.x >> shift, py = path.y >> shift
        guard let url = RainViewerMaps.tileURL(template: rvTemplate, z: nz, x: px, y: py) else { result(nil, nil); return }
        var req = URLRequest(url: url)
        req.setValue(HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, error in
            guard let data, shift > 0 else { result(data, error); return }
            // Crop the sub-tile out of the parent and scale it up.
            guard let img = UIImage(data: data)?.cgImage else { result(nil, error); return }
            let n = 1 << shift
            let sub = CGFloat(img.width) / CGFloat(n)
            let ox = CGFloat(path.x - (px << shift)) * sub
            let oy = CGFloat(path.y - (py << shift)) * sub
            guard let crop = img.cropping(to: CGRect(x: ox, y: oy, width: sub, height: sub)) else { result(nil, nil); return }
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256))
            let out = renderer.pngData { _ in
                UIImage(cgImage: crop).draw(in: CGRect(x: 0, y: 0, width: 256, height: 256))
            }
            result(out, nil)
        }.resume()
    }
}
