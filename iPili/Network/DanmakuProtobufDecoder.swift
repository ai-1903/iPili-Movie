//
//  DanmakuProtobufDecoder.swift
//  iPili
//
//  轻量零依赖 Protobuf Wire Format 解码器，解析 B 站 `DmSegMobileReply` / `DanmakuElem`。
//  Schema 对齐 PiliPlus `lib/grpc/bilibili/community/service/dm/v1.pbjson.dart`。
//

import Foundation

nonisolated enum DanmakuProtobufDecoder {
    struct SegmentReply: Sendable {
        let items: [DanmakuItem]
        let isClosed: Bool
    }

    /// Creates an uncompressed gRPC message for DmSegMobile.
    static func mobileSegmentRequest(cid: Int, segmentIndex: Int) -> Data {
        var message: [UInt8] = [0x10]
        appendVarint(UInt64(cid), to: &message)
        message += [0x18, 0x01, 0x20]
        appendVarint(UInt64(segmentIndex), to: &message)
        // Three varints always fit in one byte of the four-byte size field.
        return Data([0, 0, 0, 0, UInt8(message.count)] + message)
    }

    static func mobileSegmentPayload(_ frame: Data) -> Data? {
        guard frame.count >= 5, frame.first == 0 else { return nil }
        let length = frame.dropFirst().prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard length == frame.count - 5 else { return nil }
        return Data(frame.dropFirst(5))
    }

    private static func appendVarint(_ value: UInt64, to bytes: inout [UInt8]) {
        var remaining = value
        while remaining >= 0x80 {
            bytes.append(UInt8(remaining & 0x7F) | 0x80)
            remaining >>= 7
        }
        bytes.append(UInt8(remaining))
    }

    static func decode(_ data: Data) -> SegmentReply {
        var reader = WireReader(data: data)
        var items: [DanmakuItem] = []
        var state = 0

        while !reader.isAtEnd {
            guard let tag = reader.readVarint() else { break }
            let fieldNumber = Int(tag >> 3)
            let wireType = Int(tag & 0x7)

            switch (fieldNumber, wireType) {
            case (1, 2):
                if let slice = reader.readLengthDelimited(), let elem = decodeElem(slice) {
                    items.append(elem)
                }
            case (2, 0):
                state = Int(truncatingIfNeeded: reader.readVarint() ?? 0)
            default:
                if !reader.skip(wireType: wireType) { return SegmentReply(items: items, isClosed: state == 1) }
            }
        }

        return SegmentReply(items: items, isClosed: state == 1)
    }

    private static func decodeElem(_ data: Data) -> DanmakuItem? {
        var reader = WireReader(data: data)
        var id: Int64 = 0
        var progressMs = 0
        var rawMode = 1
        var fontSize = 25
        var color: UInt32 = 0xFFFFFF
        var content = ""
        var weight = 0
        var pool = 0
        var colorful = 0

        while !reader.isAtEnd {
            guard let tag = reader.readVarint() else { break }
            let fieldNumber = Int(tag >> 3)
            let wireType = Int(tag & 0x7)

            switch (fieldNumber, wireType) {
            case (1, 0):
                id = Int64(bitPattern: reader.readVarint() ?? 0)
            case (2, 0):
                progressMs = Int(Int32(truncatingIfNeeded: reader.readVarint() ?? 0))
            case (3, 0):
                rawMode = Int(Int32(truncatingIfNeeded: reader.readVarint() ?? 1))
            case (4, 0):
                fontSize = Int(Int32(truncatingIfNeeded: reader.readVarint() ?? 25))
            case (5, 0):
                color = UInt32(truncatingIfNeeded: reader.readVarint() ?? 0xFFFFFF)
            case (7, 2):
                if let strData = reader.readLengthDelimited() {
                    content = String(decoding: strData, as: UTF8.self)
                }
            case (9, 0):
                weight = Int(Int32(truncatingIfNeeded: reader.readVarint() ?? 0))
            case (11, 0):
                pool = Int(Int32(truncatingIfNeeded: reader.readVarint() ?? 0))
            case (24, 0):
                colorful = Int(Int32(truncatingIfNeeded: reader.readVarint() ?? 0))
            default:
                if !reader.skip(wireType: wireType) { break }
            }
        }

        guard !content.isEmpty, progressMs >= 0 else { return nil }
        // 过滤高级特效弹幕（mode 7/8/9 或 pool 2）
        guard rawMode >= 1 && rawMode <= 6 && pool != 2 else { return nil }

        return DanmakuItem(
            id: id,
            progressMs: progressMs,
            mode: DanmakuMode(rawMode: rawMode),
            fontSize: fontSize > 0 ? fontSize : 25,
            colorRGB: color,
            content: content,
            weight: weight,
            pool: pool,
            colorful: colorful
        )
    }

    // MARK: - Minimal Protobuf Wire Reader

    private struct WireReader {
        let bytes: [UInt8]
        var offset: Int = 0

        init(data: Data) {
            self.bytes = Array(data)
        }

        var isAtEnd: Bool { offset >= bytes.count }

        mutating func readVarint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while offset < bytes.count {
                let byte = bytes[offset]
                offset += 1
                result |= UInt64(byte & 0x7F) << shift
                if (byte & 0x80) == 0 {
                    return result
                }
                shift += 7
                if shift >= 64 { return nil }
            }
            return nil
        }

        mutating func readLengthDelimited() -> Data? {
            guard let lengthValue = readVarint() else { return nil }
            guard lengthValue <= UInt64(bytes.count - offset) else { return nil }
            let length = Int(lengthValue)
            let slice = Data(bytes[offset..<(offset + length)])
            offset += length
            return slice
        }

        mutating func skip(wireType: Int) -> Bool {
            switch wireType {
            case 0:
                return readVarint() != nil
            case 1:
                guard offset + 8 <= bytes.count else { return false }
                offset += 8
                return true
            case 2:
                return readLengthDelimited() != nil
            case 5:
                guard offset + 4 <= bytes.count else { return false }
                offset += 4
                return true
            default:
                return false
            }
        }
    }
}
