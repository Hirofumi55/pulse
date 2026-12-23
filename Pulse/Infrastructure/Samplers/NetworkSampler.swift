//
//  NetworkSampler.swift
//  Pulse
//
//  Created by Pulse Project. Licensed under MIT.
//

import Darwin
import Foundation

/// sysctl からネットワーク通信速度を取得する Sampler。
actor NetworkSampler: Sampler {
    private let excludedInterfacePrefixes = [
        "lo",
        "awdl",
        "llw",
        "utun",
        "bridge",
        "gif",
        "stf",
        "p2p",
    ]

    private var previousSamples: [String: NetworkRawStats] = [:]
    private var orderedNames: [String] = []
    // 速度計算をシステム時計の手動変更や時刻補正から独立させる。
    private let bootDate = Date.now.addingTimeInterval(-ProcessInfo.processInfo.systemUptime)

    func sample() async throws -> NetworkMetrics {
        try Task.checkCancellation()
        let rawStats = try sampleRawStats()
        try Task.checkCancellation()
        return makeMetrics(from: rawStats)
    }

    func makeMetrics(from rawStats: [NetworkRawStats]) -> NetworkMetrics {
        var current: [String: NetworkRawStats] = [:]
        current.reserveCapacity(rawStats.count)
        for row in rawStats where shouldIncludeInterface(named: row.name) {
            if let existing = current[row.name], existing.timestamp > row.timestamp { continue }
            current[row.name] = row
        }

        // 構成が同じ間はインターフェース名の自然順を再利用する。
        if current.count != orderedNames.count || !orderedNames.allSatisfy({ current[$0] != nil }) {
            orderedNames = current.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }

        var interfaces: [InterfaceInfo] = []
        interfaces.reserveCapacity(current.count)
        for name in orderedNames {
            guard let row = current[name] else { continue }
            interfaces.append(makeInterfaceInfo(from: row))
            if let previous = previousSamples[name], row.timestamp <= previous.timestamp {
                current[name] = previous
            }
        }
        previousSamples = current
        return NetworkMetrics(interfaces: interfaces)
    }

    private func sampleRawStats() throws -> [NetworkRawStats] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        let sizeResult = mib.withUnsafeMutableBufferPointer { pointer in
            sysctl(pointer.baseAddress, u_int(pointer.count), nil, &length, nil, 0)
        }

        guard sizeResult == 0 else {
            throw SamplerError.sysctlFailed
        }

        guard length > 0 else {
            throw SamplerError.insufficientData
        }

        var buffer = [UInt8](repeating: 0, count: length)
        let dataResult = buffer.withUnsafeMutableBytes { rawBuffer in
            mib.withUnsafeMutableBufferPointer { pointer in
                sysctl(pointer.baseAddress, u_int(pointer.count), rawBuffer.baseAddress, &length, nil, 0)
            }
        }

        guard dataResult == 0 else {
            throw SamplerError.sysctlFailed
        }

        let timestamp = bootDate.addingTimeInterval(ProcessInfo.processInfo.systemUptime)
        return try parseRawStats(from: buffer, validLength: length, timestamp: timestamp)
    }

    private func parseRawStats(
        from buffer: [UInt8],
        validLength: Int,
        timestamp: Date
    ) throws -> [NetworkRawStats] {
        var stats: [NetworkRawStats] = []
        var offset = 0
        let headerSize = 4
        let messageSize = MemoryLayout<if_msghdr2>.stride
        let limit = min(validLength, buffer.count)

        while offset + headerSize <= limit {
            let (messageLength, messageType) = buffer.withUnsafeBytes { rawBuffer -> (Int, UInt8) in
                let length = Int(rawBuffer.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                let type = rawBuffer.loadUnaligned(fromByteOffset: offset + 3, as: UInt8.self)
                return (length, type)
            }

            guard messageLength >= headerSize, offset + messageLength <= limit else {
                throw SamplerError.unexpectedFormat
            }

            defer {
                offset += messageLength
            }

            guard
                messageType == UInt8(RTM_IFINFO2),
                messageLength >= messageSize
            else {
                continue
            }

            let message = buffer.withUnsafeBytes { rawBuffer in
                rawBuffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
            }

            guard
                let name = interfaceName(
                    from: buffer,
                    messageOffset: offset,
                    messageLength: messageLength
                )
            else {
                continue
            }

            stats.append(
                NetworkRawStats(
                    name: name,
                    downloadBytes: message.ifm_data.ifi_ibytes,
                    uploadBytes: message.ifm_data.ifi_obytes,
                    flags: UInt32(bitPattern: message.ifm_flags),
                    timestamp: timestamp
                )
            )
        }

        return stats
    }

    private func makeInterfaceInfo(from rawStat: NetworkRawStats) -> InterfaceInfo {
        let speed = calculateSpeed(for: rawStat)

        return InterfaceInfo(
            id: rawStat.name,
            displayName: rawStat.name,
            downloadBytesPerSecond: speed.download,
            uploadBytesPerSecond: speed.upload,
            isActive: isInterfaceActive(flags: rawStat.flags)
        )
    }

    private func calculateSpeed(for rawStat: NetworkRawStats) -> (download: UInt64, upload: UInt64) {
        guard let previousSample = previousSamples[rawStat.name] else {
            return (0, 0)
        }

        let elapsedSeconds = rawStat.timestamp.timeIntervalSince(previousSample.timestamp)
        guard elapsedSeconds > 0 else {
            return (0, 0)
        }

        let downloadDelta = difference(current: rawStat.downloadBytes, previous: previousSample.downloadBytes)
        let uploadDelta = difference(current: rawStat.uploadBytes, previous: previousSample.uploadBytes)

        return (
            bytesPerSecond(downloadDelta, elapsedSeconds: elapsedSeconds),
            bytesPerSecond(uploadDelta, elapsedSeconds: elapsedSeconds)
        )
    }

    private func interfaceName(
        from buffer: [UInt8],
        messageOffset: Int,
        messageLength: Int
    ) -> String? {
        guard
            let nameLengthOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_nlen),
            let dataOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data)
        else {
            return nil
        }

        let addressOffset = messageOffset + MemoryLayout<if_msghdr2>.stride
        let addressLimit = min(messageOffset + messageLength, buffer.count)
        guard addressOffset + dataOffset <= addressLimit else {
            return nil
        }

        let nameLength = Int(buffer[addressOffset + nameLengthOffset])
        let nameStart = addressOffset + dataOffset
        let availableLength = min(nameLength, addressLimit - nameStart)
        guard availableLength > 0 else {
            return nil
        }

        let nameBytes = buffer[nameStart..<(nameStart + availableLength)].filter { byte in
            byte != 0
        }

        guard !nameBytes.isEmpty else {
            return nil
        }

        return String(bytes: nameBytes, encoding: .utf8)
    }

    private func shouldIncludeInterface(named name: String) -> Bool {
        !excludedInterfacePrefixes.contains { prefix in
            name.hasPrefix(prefix)
        }
    }

    private func isInterfaceActive(flags: UInt32) -> Bool {
        let up = (flags & UInt32(IFF_UP)) != 0
        let running = (flags & UInt32(IFF_RUNNING)) != 0
        let loopback = (flags & UInt32(IFF_LOOPBACK)) != 0
        return up && running && !loopback
    }

    private func bytesPerSecond(_ bytes: UInt64, elapsedSeconds: TimeInterval) -> UInt64 {
        let value = Double(bytes) / elapsedSeconds

        guard value.isFinite, value > 0 else {
            return 0
        }

        if value >= Double(UInt64.max) {
            return UInt64.max
        }

        return UInt64(value)
    }

    private func difference(current: UInt64, previous: UInt64) -> UInt64 {
        if current >= previous {
            current - previous
        } else {
            0
        }
    }
}

struct NetworkRawStats: Sendable, Equatable {
    let name: String
    let downloadBytes: UInt64
    let uploadBytes: UInt64
    let flags: UInt32
    let timestamp: Date
}
