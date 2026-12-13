import XCTest
#if canImport(SkyGlassCore)
@testable import SkyGlassCore
#else
@testable import SkyGlass
#endif

/// Decoder tests against JSON captured from the live APIs on 14 Dec 2026 (AWST).
final class DecoderTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: name, withExtension: "json")
        #else
        let bundle = Bundle(for: DecoderTests.self)
        let url = bundle.url(forResource: name, withExtension: "json")
        #endif
        return try Data(contentsOf: XCTUnwrap(url, "missing fixture \(name)"))
    }

    func testAdsbLolPointDecodes() throws {
        let r = try JSONDecoder().decode(ADSBv2Response.self, from: fixture("adsblol"))
        XCTAssertEqual(r.aircraft.count, 65)
        XCTAssertEqual(r.message, "No error")
        // adsb.lol "now" is milliseconds -> must land in a sane year
        let year = Calendar(identifier: .gregorian).component(.year, from: r.snapshot)
        XCTAssertEqual(year, 2026)
        let ac = r.toAircraft(source: .adsbLol)
        XCTAssertFalse(ac.isEmpty)
        let jet = try XCTUnwrap(ac.first { $0.hex == "4070ed" })
        XCTAssertEqual(jet.callsign, "EXS20H")
        XCTAssertEqual(jet.registration, "G-JZHZ")
        XCTAssertEqual(jet.typeCode, "B738")
        XCTAssertEqual(jet.altitudeBaroFt, 23800)
        XCTAssertEqual(jet.verticalRateFpm, -1600)
        XCTAssertEqual(jet.squawk, "3114")
        XCTAssertFalse(jet.isEmergency)
        XCTAssertEqual(jet.airlineICAO, "EXS")
        // "ground" altitude strings decode as onGround
        XCTAssertTrue(ac.contains { $0.onGround })
        XCTAssertTrue(ac.filter { $0.onGround }.allSatisfy { $0.altitudeFt == 0 })
    }

    func testAdsbFiDecodes() throws {
        let r = try JSONDecoder().decode(ADSBv2Response.self, from: fixture("adsbfi"))
        XCTAssertGreaterThan(r.aircraft.count, 10)
        let year = Calendar(identifier: .gregorian).component(.year, from: r.snapshot)
        XCTAssertEqual(year, 2026) // adsb.fi "now" is seconds
        let ac = r.toAircraft(source: .adsbFi)
        XCTAssertTrue(ac.contains { $0.typeDescription != nil })
    }

    func testMilitaryFlag() throws {
        let r = try JSONDecoder().decode(ADSBv2Response.self, from: fixture("adsblol_mil"))
        let ac = r.toAircraft(source: .adsbLol)
        XCTAssertFalse(ac.isEmpty)
        XCTAssertTrue(ac.allSatisfy { $0.isMilitary })
    }

    func testLossyArraySkipsNull() throws {
        let json = #"{"ac":[null,{"hex":"abc123","lat":1,"lon":2,"alt_baro":1000},{"not":"aircraft"}],"now":1797193841008}"#
        let r = try JSONDecoder().decode(ADSBv2Response.self, from: Data(json.utf8))
        XCTAssertEqual(r.aircraft.map(\.hex), ["abc123"])
    }

    func testLossyArraySkipsGarbage() throws {
        let json = #"{"ac":[{"hex":"abc123","lat":1,"lon":2,"alt_baro":1000},{"lat":"x"},{"hex":"def456","lat":3,"lon":4,"alt_baro":"ground"}],"now":1797193841008}"#
        let r = try JSONDecoder().decode(ADSBv2Response.self, from: Data(json.utf8))
        XCTAssertEqual(r.aircraft.map(\.hex), ["abc123", "def456"])
    }

    func testOpenSkyDecodes() throws {
        let r = try JSONDecoder().decode(OpenSkyResponse.self, from: fixture("opensky_synthetic"))
        XCTAssertEqual(r.states.count, 2) // short vector skipped
        let ac = r.toAircraft()
        let jet = try XCTUnwrap(ac.first { $0.hex == "4070ed" })
        XCTAssertEqual(jet.callsign, "EXS20H")
        XCTAssertEqual(jet.altitudeBaroFt, 23800)
        XCTAssertEqual(jet.groundSpeedKt ?? 0, 327.1, accuracy: 0.5)
        XCTAssertEqual(jet.category, "A3")
        XCTAssertEqual(jet.originCountry, "United Kingdom")
        XCTAssertTrue(ac.first { $0.hex == "400abc" }?.onGround ?? false)
    }

    func testAdsbdbRoute() throws {
        let r = try JSONDecoder().decode(AdsbdbCallsignResponse.self, from: fixture("adsbdb_cs"))
        let route = try XCTUnwrap(r.route)
        XCTAssertEqual(route.origin.code, "VIE")
        XCTAssertEqual(route.destination.icao, "EGGD")
        XCTAssertEqual(route.airlineName, "Jet2.com")
        XCTAssertEqual(route.callsignIATA, "LS20H")
        let mid = GeoPoint(latitude: 51.545, longitude: -1.008)
        XCTAssertGreaterThan(route.progress(at: mid), 0.9)
        XCTAssertTrue(route.isPlausible(for: mid))
        let unknown = try JSONDecoder().decode(AdsbdbCallsignResponse.self, from: fixture("adsbdb_unknown"))
        XCTAssertNil(unknown.route)
    }

    func testAdsbdbAircraft() throws {
        let r = try JSONDecoder().decode(AdsbdbAircraftResponse.self, from: fixture("adsbdb_ac"))
        XCTAssertEqual(r.aircraft?.registration, "G-JZHZ")
        XCTAssertEqual(r.aircraft?.manufacturer, "Boeing")
    }

    func testPlanespotters() throws {
        let r = try JSONDecoder().decode(PlanespottersResponse.self, from: fixture("planespotters"))
        let p = try XCTUnwrap(r.photos.first)
        XCTAssertEqual(p.photographer, "Florencio Martin Melian")
        XCTAssertEqual(p.bestImage.size?.width, 498)
        XCTAssertTrue(p.link.absoluteString.contains("planespotters.net/photo/"))
    }

    func testOpenMeteo() throws {
        let r = try JSONDecoder().decode(OpenMeteoResponse.self, from: fixture("openmeteo"))
        let f = r.toForecast()
        XCTAssertEqual(f.timeZone.identifier, "Australia/Perth")
        XCTAssertNotNil(f.current?.temperatureC)
        XCTAssertEqual(f.daily.count, 10)
        XCTAssertEqual(f.hourly.count, 240)
        XCTAssertNotNil(f.daily.first?.sunrise)
        XCTAssertNotNil(f.hourly.first?.wind850Kt)
    }

    func testRainViewer() throws {
        let r = try JSONDecoder().decode(RainViewerMaps.self, from: fixture("rainviewer"))
        XCTAssertEqual(r.host, "https://tilecache.rainviewer.com")
        XCTAssertFalse(r.radar.past.isEmpty)
        let t = r.tileTemplate(for: r.radar.past.last!)
        let url = RainViewerMaps.tileURL(template: t, z: 6, x: 52, y: 37)
        XCTAssertEqual(url?.absoluteString, "https://tilecache.rainviewer.com" + r.radar.past.last!.path + "/256/6/52/37/2/1_1.png")
    }

    func testMETAR() throws {
        let r = try JSONDecoder().decode([METARReport].self, from: fixture("metar"))
        let m = try XCTUnwrap(r.first)
        XCTAssertEqual(m.icaoId, "YPPH")
        XCTAssertEqual(m.visibilityStatuteMiles, 6)
        XCTAssertEqual(m.ceilingFt, 3400)
        XCTAssertEqual(m.flightCategory, .VFR)
        XCTAssertEqual(m.windDescription, "190° 6 kt")
        let bbox = try JSONDecoder().decode([METARReport].self, from: fixture("metar_bbox"))
        let nearest = METARQuery.nearest(bbox, to: GeoPoint(latitude: -31.95, longitude: 115.86))
        XCTAssertNotNil(nearest)
    }
}
