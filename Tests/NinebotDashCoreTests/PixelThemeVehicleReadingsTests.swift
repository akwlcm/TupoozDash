// Copyright (c) 2026 cixiangtao
// SPDX-License-Identifier: GPL-3.0-only
// See NOTICE for the NinebotDash engine attribution.

import CoreVideo
import NinebotDashCore
import XCTest

final class PixelThemeVehicleReadingsTests: XCTestCase {
    func testFiveInchFooterShowsOnlyAvailableVehicleReadings() throws {
        // Sample the two plain footer slots, clear of the trip, peak and clock.
        for theme in [DashboardTheme.pocketArcade, .coinOp] {
            let pocket = theme == .pocketArcade
            let batteryX = pocket ? 340..<510 : 20..<200
            let batteryY = pocket ? 417..<444 : 428..<475
            let rangeX = pocket ? 340..<510 : 700..<830
            let rangeY = pocket ? 448..<474 : 428..<475
            let iconX = pocket ? 342..<386 : 25..<76

            func check(_ percent: Int?, _ volts: Double?, _ range: Double?,
                       batteryVisible: Bool, rangeVisible: Bool) throws {
                let snapshot = TelemetrySnapshot(vehicleBatteryPercent: percent, vehicleBatteryVoltage: volts,
                                                 vehicleRangeKm: range, batteryLevel: 0.98, dashboardConnected: true)
                let frame = try XCTUnwrap(DashboardRenderer().renderPixelBuffer(snapshot: snapshot, theme: theme, screenProfile: .fiveInch))
                CVPixelBufferLockBaseAddress(frame, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
                let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt32.self)
                let stride = CVPixelBufferGetBytesPerRow(frame) / MemoryLayout<UInt32>.stride
                func hasInk(_ xs: Range<Int>, _ ys: Range<Int>) -> Bool {
                    let background = pixels[ys.lowerBound * stride + xs.lowerBound]
                    return ys.contains { y in xs.contains { x in pixels[y * stride + x] != background } }
                }
                XCTAssertEqual(hasInk(batteryX, batteryY), batteryVisible, theme.rawValue)
                XCTAssertEqual(hasInk(iconX, batteryY), percent != nil, theme.rawValue)
                XCTAssertEqual(hasInk(rangeX, rangeY), rangeVisible, theme.rawValue)
            }

            try check(nil, nil, nil, batteryVisible: false, rangeVisible: false)
            try check(78, nil, nil, batteryVisible: true, rangeVisible: false)
            try check(nil, nil, 42, batteryVisible: false, rangeVisible: true)
            try check(nil, 66.5, nil, batteryVisible: true, rangeVisible: false)
            try check(0, nil, 0, batteryVisible: true, rangeVisible: true)
            try check(nil, nil, 6553.5, batteryVisible: false, rangeVisible: false)
        }
    }
}
