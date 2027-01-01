//
//  ByteFormatterTests.swift
//  PulseTests
//
//  Created by Pulse Project. Licensed under MIT.
//

import Foundation
import Testing

@testable import Pulse

@Suite("Byte Formatter Tests")
struct ByteFormatterTests {
    private let japanese = Locale(identifier: "ja_JP")

    @Test("小数点は地域に従い、メニューバーの短縮単位と桁上がりは維持する")
    func localizedDecimalSeparator() {
        let br = Locale(identifier: "pt_BR")
        let mx = Locale(identifier: "es_MX")
        #expect(ByteFormatter.string(from: 1_500, dataUnit: .si, locale: br) == "1,5KB")
        #expect(ByteFormatter.string(from: 1_500, dataUnit: .si, locale: mx) == "1.5KB")
        #expect(ByteFormatter.rateString(from: 1_536, dataUnit: .iec, unitStyle: .compact, locale: br) == "1,5K/s")
        #expect(ByteFormatter.string(from: 999_600, dataUnit: .si, locale: br) == "1,0MB")
    }

    @Test("IEC boundary values are formatted")
    func iecBoundaryValues() {
        #expect(ByteFormatter.string(from: 0, dataUnit: .iec, locale: japanese) == "0B")
        #expect(ByteFormatter.string(from: 1_024, dataUnit: .iec, locale: japanese) == "1.0KB")
        #expect(ByteFormatter.string(from: 1_048_576, dataUnit: .iec, locale: japanese) == "1.0MB")
        #expect(ByteFormatter.string(from: 1_073_741_824, dataUnit: .iec, locale: japanese) == "1.0GB")
        #expect(ByteFormatter.string(from: 1_099_511_627_776, dataUnit: .iec, locale: japanese) == "1.0TB")
    }

    @Test("SI boundary values are formatted")
    func siBoundaryValues() {
        #expect(ByteFormatter.string(from: 0, dataUnit: .si, locale: japanese) == "0B")
        #expect(ByteFormatter.string(from: 1_000, dataUnit: .si, locale: japanese) == "1.0KB")
        #expect(ByteFormatter.string(from: 1_000_000, dataUnit: .si, locale: japanese) == "1.0MB")
        #expect(ByteFormatter.string(from: 1_000_000_000, dataUnit: .si, locale: japanese) == "1.0GB")
        #expect(ByteFormatter.string(from: 1_000_000_000_000, dataUnit: .si, locale: japanese) == "1.0TB")
    }

    @Test("Compact units and rates are formatted")
    func compactUnitsAndRates() {
        #expect(
            ByteFormatter.string(from: 1_048_576, dataUnit: .iec, unitStyle: .compact, locale: japanese) == "1.0M"
        )
        #expect(
            ByteFormatter.rateString(from: 524_288, dataUnit: .iec, unitStyle: .compact, locale: japanese) == "512K/s"
        )
    }

    @Test("Rounded values promote to next unit at boundary")
    func roundedValuesPromoteToNextUnit() {
        #expect(ByteFormatter.string(from: 999_600, dataUnit: .si, locale: japanese) == "1.0MB")
        #expect(ByteFormatter.string(from: 1_048_100, dataUnit: .iec, locale: japanese) == "1.0MB")
    }
}
