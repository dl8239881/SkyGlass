import XCTest
#if canImport(SkyGlassCore)
@testable import SkyGlassCore
#else
@testable import SkyGlass
#endif

final class LogicTests: XCTestCase {
    let perth = GeoPoint(latitude: -31.95, longitude: 115.86)
    let sydney = GeoPoint(latitude: -33.94, longitude: 151.18)

    func testDistanceAndBearing() {
        XCTAssertEqual(Geo.distanceNM(perth, sydney), 1765, accuracy: 15)
        XCTAssertEqual(Geo.bearing(from: perth, to: sydney), 103.5, accuracy: 1)
        let d = Geo.destination(from: perth, bearingDeg: 90, distanceNM: 60)
        XCTAssertEqual(Geo.distanceNM(perth, d), 60, accuracy: 0.1)
        XCTAssertEqual(Geo.compassPoint(359), "N")
        XCTAssertEqual(Geo.compassPoint(225), "SW")
        XCTAssertEqual(Geo.angleDelta(350, 10), 20, accuracy: 0.001)
    }

    func testElevationAngle() {
        let target = Geo.destination(from: perth, bearingDeg: 0, distanceNM: 10)
        let e = Geo.elevationAngle(observer: perth, target: target, targetAltM: 3048)
        XCTAssertEqual(e, 9.2, accuracy: 0.5)
        let far = Geo.destination(from: perth, bearingDeg: 0, distanceNM: 200)
        XCTAssertLessThan(Geo.elevationAngle(observer: perth, target: far, targetAltM: 3000), 0)
    }

    func testDeadReckoning() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let a = Aircraft(hex: "ABC123", position: perth, altitudeBaroFt: 30000, groundSpeedKt: 360,
                         trackDeg: 90, source: .adsbLol, positionTimestamp: t0)
        XCTAssertEqual(a.hex, "abc123")
        let p = a.predictedPosition(at: t0.addingTimeInterval(10))!
        XCTAssertEqual(Geo.distanceNM(perth, p), 1.0, accuracy: 0.01)
        let capped = a.predictedPosition(at: t0.addingTimeInterval(600))!
        XCTAssertEqual(Geo.distanceNM(perth, capped), 3.0, accuracy: 0.01)
        let turning = Aircraft(hex: "x", position: perth, groundSpeedKt: 360, trackDeg: 0,
                               trackRateDegPerSec: 3, source: .adsbLol, positionTimestamp: t0)
        let tp = turning.predictedPosition(at: t0.addingTimeInterval(20))!
        XCTAssertGreaterThan(tp.longitude, perth.longitude)
    }

    func testSquawks() {
        XCTAssertEqual(SquawkAlert(squawk: "7700", emergencyField: nil), .emergency)
        XCTAssertEqual(SquawkAlert(squawk: "7500", emergencyField: "none"), .hijack)
        XCTAssertNil(SquawkAlert(squawk: "1200", emergencyField: "none"))
        XCTAssertEqual(SquawkAlert(squawk: "1200", emergencyField: "minfuel"), .reported)
    }

    func testFilter() {
        var f = AircraftFilter()
        XCTAssertFalse(f.isActive)
        let a = Aircraft(hex: "a", typeCode: "B738", position: perth, altitudeBaroFt: 35000, source: .adsbLol, positionTimestamp: Date())
        XCTAssertTrue(f.matches(a))
        f.maxAltitudeFt = 10000
        XCTAssertFalse(f.matches(a))
        f = AircraftFilter(); f.typeQuery = "a320, b73"
        XCTAssertTrue(f.matches(a))
        f.militaryOnly = true
        XCTAssertFalse(f.matches(a))
    }

    func testSearchClassify() {
        XCTAssertEqual(AircraftSearch.classify("4070ED"), .hex("4070ed"))
        XCTAssertEqual(AircraftSearch.classify("vh-oqa"), .registration("VH-OQA"))
        XCTAssertEqual(AircraftSearch.classify("N12345"), .registration("N12345"))
        XCTAssertEqual(AircraftSearch.classify("qfa 9"), .callsign("QFA9"))
    }

    func testPollingBackoff() {
        var p = PollingPolicy(baseInterval: 5)
        XCTAssertEqual(p.nextDelay(source: .adsbLol, jitter: 0), 5)
        XCTAssertEqual(p.nextDelay(source: .openSky, jitter: 0), 15)
        p.recordFailure()
        p.recordFailure()
        XCTAssertEqual(p.nextDelay(source: .adsbLol, jitter: 0), 20)
        for _ in 0..<10 { p.recordFailure() }
        XCTAssertEqual(p.nextDelay(source: .adsbLol, jitter: 0), 120)
        p.recordSuccess()
        let now = Date()
        p.recordFailure(retryAfter: 300, now: now)
        XCTAssertEqual(p.nextDelay(source: .adsbLol, now: now, jitter: 0), 300, accuracy: 0.01)
        XCTAssertEqual(PollingPolicy.parseRetryAfter("42"), 42)
        XCTAssertNil(PollingPolicy.parseRetryAfter("soon"))
    }

    func testViewport() {
        let q1 = ViewportQuery(center: perth, radiusNM: 50)
        XCTAssertTrue(q1.needsRefetch(comparedTo: nil))
        XCTAssertFalse(ViewportQuery(center: perth, radiusNM: 55).needsRefetch(comparedTo: q1))
        XCTAssertTrue(ViewportQuery(center: perth, radiusNM: 120).needsRefetch(comparedTo: q1))
        let moved = Geo.destination(from: perth, bearingDeg: 0, distanceNM: 30)
        XCTAssertTrue(ViewportQuery(center: moved, radiusNM: 50).needsRefetch(comparedTo: q1))
        XCTAssertEqual(Geo.viewportRadiusNM(center: perth, latitudeDelta: 100, longitudeDelta: 100), 250)
    }

    func testAltitudeColor() {
        XCTAssertEqual(AltitudeColor.color(altitudeFt: nil, onGround: true), AltitudeColor.ground)
        let low = AltitudeColor.color(altitudeFt: 1000)
        let high = AltitudeColor.color(altitudeFt: 40000)
        XCTAssertGreaterThan(low.r, high.r - 0.3)
        XCTAssertGreaterThan(high.b, low.b)
    }

    func testUnits() {
        let u = UnitPreferences()
        XCTAssertEqual(u.altitude(35000), "FL350")
        XCTAssertEqual(u.altitude(4500), "4,500 ft")
        XCTAssertEqual(u.altitude(0, onGround: true), "Ground")
        XCTAssertEqual(u.speed(450.4), "450 kt")
        XCTAssertEqual(u.verticalRate(-1600), "↓ 1,600 fpm")
        let m = UnitPreferences(speed: .kmh, altitude: .meters, distance: .kilometers, temperature: .fahrenheit)
        XCTAssertEqual(m.speed(100), "185 km/h")
        XCTAssertEqual(m.distance(1), "1.9 km")
        XCTAssertEqual(m.temperature(0), "32°")
    }

    func testEvents() {
        let t = Date()
        var air = Aircraft(hex: "a", position: perth, altitudeBaroFt: 3000, groundSpeedKt: 160, source: .adsbLol, positionTimestamp: t)
        var ground = air; ground.onGround = true; ground.altitudeBaroFt = nil
        XCTAssertEqual(FlightEventDetector.events(previous: air, current: ground), [.landed])
        air.squawk = "7700"
        XCTAssertEqual(FlightEventDetector.events(previous: nil, current: air), [.emergency(.emergency)])
    }

    func testTrackHistory() {
        var h = TrackHistory()
        let t = Date()
        let a = Aircraft(hex: "a", position: perth, source: .adsbLol, positionTimestamp: t)
        h.record([a]); h.record([a])
        XCTAssertEqual(h.trail(for: "a").count, 1)
        var b = a; b.position = Geo.destination(from: perth, bearingDeg: 0, distanceNM: 1)
        h.record([b])
        XCTAssertEqual(h.trail(for: "a").count, 2)
        h.prune(olderThan: t.addingTimeInterval(10))
        XCTAssertTrue(h.trail(for: "a").isEmpty)
    }

    func testCardPatternIsDeterministicAndNonModular() {
        let s1 = CardPattern.stripes(seed: "4070ed", totalWidth: 300)
        let s2 = CardPattern.stripes(seed: "4070ed", totalWidth: 300)
        XCTAssertEqual(s1, s2)
        XCTAssertEqual(s1.count, 54)
        let end = s1.last!.x + s1.last!.width
        XCTAssertLessThanOrEqual(end, 300.01)
        // Widths must not be integer multiples of a common module (i.e. not a symbology).
        let widths = Set(s1.map { ($0.width * 100).rounded() })
        XCTAssertGreaterThan(widths.count, 30)
        XCTAssertEqual(CardPattern.trackingURL(hex: "4070ED").absoluteString, "https://globe.adsb.lol/?icao=4070ed")
    }

    func testNoveltyCardFromFlight() {
        let route = FlightRoute(callsign: "EXS20H", callsignIATA: "LS20H", airlineName: "Jet2.com", airlineICAO: "EXS",
                                airlineIATA: "LS", airlineCountry: "GB",
                                origin: AirportInfo(icao: "LOWW", iata: "VIE", name: "Vienna", municipality: "Vienna", countryISO: "AT", countryName: nil, location: GeoPoint(latitude: 48.11, longitude: 16.57), elevationFt: 600),
                                destination: AirportInfo(icao: "EGGD", iata: "BRS", name: "Bristol", municipality: "Bristol", countryISO: "GB", countryName: nil, location: GeoPoint(latitude: 51.38, longitude: -2.72), elevationFt: 622))
        let a = Aircraft(hex: "4070ed", callsign: "EXS20H", position: GeoPoint(latitude: 51.5, longitude: -1.0), groundSpeedKt: 320, source: .adsbLol, positionTimestamp: Date())
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let c = NoveltyCardData.from(aircraft: a, route: route, now: now)
        XCTAssertEqual(c.originCode, "VIE")
        XCTAssertEqual(c.originName, "Vienna")
        XCTAssertEqual(c.destinationCode, "BRS")
        XCTAssertEqual(c.destinationName, "Bristol")
        XCTAssertEqual(c.flightNumber, "LS20H")
        XCTAssertEqual(c.airlineName, "Jet2.com")
        XCTAssertNotNil(c.distanceNM)
        XCTAssertNotNil(c.departure)
        XCTAssertNotNil(c.arrival)
        XCTAssertLessThan(c.departure!, now)
        XCTAssertGreaterThan(c.arrival!, now.addingTimeInterval(-120))
        XCTAssertEqual(CardText.dash(nil), "—")
        XCTAssertEqual(CardText.dash("  "), "—")
        XCTAssertEqual(CardText.dash("???"), "—")
        XCTAssertEqual(CardText.dash("PER"), "PER")
        let bare = NoveltyCardData.from(aircraft: Aircraft(hex: "abc", position: nil, source: .adsbLol, positionTimestamp: now), route: nil, now: now)
        XCTAssertEqual(bare.airlineName, "")
        XCTAssertNil(bare.departure)
        XCTAssertNil(bare.distanceNM)
        XCTAssertEqual(CardPattern.trackingURL(hex: a.hex).absoluteString, "https://globe.adsb.lol/?icao=\(a.hex)")
    }
}
