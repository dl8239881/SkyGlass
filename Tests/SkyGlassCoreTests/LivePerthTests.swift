import XCTest
#if canImport(SkyGlassCore)
@testable import SkyGlassCore
#else
@testable import SkyGlass
#endif

/// Decodes responses captured live for Perth (−31.95, 115.86) on 14 Dec 2026.
final class LivePerthTests: XCTestCase {
    private let perth = GeoPoint(latitude: -31.95, longitude: 115.86)

    private func fixture(_ name: String) throws -> Data {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: name, withExtension: "json")
        #else
        let bundle = Bundle(for: LivePerthTests.self)
        let url = bundle.url(forResource: name, withExtension: "json")
        #endif
        return try Data(contentsOf: XCTUnwrap(url, "missing fixture \(name)"))
    }

    func testPerthAdsbLolDecodes() throws {
        let r = try JSONDecoder().decode(ADSBv2Response.self, from: fixture("perth_adsblol"))
        let year = Calendar(identifier: .gregorian).component(.year, from: r.snapshot)
        XCTAssertEqual(year, 2026)
        let ac = r.toAircraft(source: .adsbLol)
        XCTAssertFalse(ac.isEmpty)
        XCTAssertTrue(ac.contains { Geo.distanceNM(perth, $0.position ?? perth) < 30 })
        let rex = try XCTUnwrap(ac.first { $0.hex == "7c351b" })
        XCTAssertEqual(rex.displayCallsign, "RXA2353")
        XCTAssertEqual(rex.altitudeBaroFt, 4000)
        XCTAssertTrue(ac.contains { $0.onGround })
    }

    func testPerthAdsbFiDecodes() throws {
        let r = try JSONDecoder().decode(ADSBv2Response.self, from: fixture("perth_adsbfi"))
        let year = Calendar(identifier: .gregorian).component(.year, from: r.snapshot)
        XCTAssertEqual(year, 2026)
        let ac = r.toAircraft(source: .adsbFi)
        XCTAssertGreaterThan(ac.count, 3)
        XCTAssertTrue(ac.contains { Geo.distanceNM(perth, $0.position ?? perth) < 30 })
    }

    func testPerthOpenMeteoDecodes() throws {
        let r = try JSONDecoder().decode(OpenMeteoResponse.self, from: fixture("perth_openmeteo"))
        XCTAssertEqual(r.timezone, "Australia/Perth")
        let forecast = r.toForecast()
        let current = try XCTUnwrap(forecast.current)
        XCTAssertEqual(current.temperatureC ?? -99, 17.7, accuracy: 0.01)
        XCTAssertEqual(current.condition, .clear)
        XCTAssertGreaterThan(forecast.hourly.count, 24)
        XCTAssertGreaterThan(forecast.daily.count, 7)
        XCTAssertEqual(forecast.location.latitude, -31.95, accuracy: 0.01)
    }

    func testPerthMETARDecodes() throws {
        let reports = try JSONDecoder().decode([METARReport].self, from: fixture("perth_metar"))
        let perthAirport = try XCTUnwrap(reports.first { $0.icaoId == "YPPH" })
        XCTAssertFalse(perthAirport.rawOb.isEmpty)
        XCTAssertTrue(perthAirport.name?.contains("Perth") == true)
        XCTAssertLessThan(Geo.distanceNM(perth, perthAirport.location), 15)
        XCTAssertNotNil(METARQuery.nearest(reports, to: perth))
    }

    func testPerthRainViewerDecodes() throws {
        let maps = try JSONDecoder().decode(RainViewerMaps.self, from: fixture("perth_rainviewer"))
        XCTAssertFalse(maps.frames.isEmpty)
        let template = maps.tileTemplate(for: maps.frames[0])
        XCTAssertTrue(template.contains("{z}/{x}/{y}"))
        XCTAssertNotNil(RainViewerMaps.tileURL(template: template, z: 6, x: 10, y: 12))
    }
}
