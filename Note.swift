import Foundation
import CoreGraphics
import ImageIO

struct Note: Sendable {
    enum Failure: LocalizedError {
        case invalid, unsupported

        var errorDescription: String? {
            switch self {
            case .invalid: "The note is damaged or uses an unsupported file format."
            case .unsupported: "This page contains an unsupported layer."
            }
        }
    }

    private static let layers = ["MAINLAYER", "LAYER1", "LAYER2", "LAYER3", "BGLAYER"]

    private let data: Data
    private let pages: [Int]
    private let isManta: Bool
    var pageCount: Int { pages.count }

    init(url: URL) throws {
        data = try Data(contentsOf: url, options: .mappedIfSafe)
        let signature = String(decoding: data.prefix(24), as: UTF8.self)
        guard signature.firstMatch(of: /^noteSN_FILE_VER_[0-9]{8}/) != nil else { throw Failure.invalid }
        let footer = try Self.metadata(data, at: Self.integer(data, at: data.count - 4))
        pages = footer.compactMap { key, value -> (number: Int, address: Int)? in
            guard let match = key.wholeMatch(of: /^PAGE_?([0-9]+)$/),
                  let number = Int(match.1), let address = Int(value) else { return nil }
            return (number, address)
        }.sorted { $0.number < $1.number }.map(\.address)
        guard !pages.isEmpty else { throw Failure.invalid }
        let header = try Self.metadata(data, at: footer["FILE_FEATURE"].flatMap(Int.init) ?? 24)
        isManta = header["APPLY_EQUIPMENT"] == "N5"
    }

    func image(page index: Int) throws -> CGImage {
        let page = try Self.metadata(data, at: pages[index])
        var (width, height) = isManta ? (1920, 2560) : (1404, 1872)
        if ["1090", "1270"].contains(page["ORIENTATION"] ?? "") {
            swap(&width, &height)
        }
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw Failure.invalid }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)

        let order = page["LAYERSEQ"]?.split(separator: ",").map(String.init) ?? Self.layers
        for name in order.reversed() where Self.layers.contains(name) {
            guard let address = page[name].flatMap(Int.init), address != 0 else { continue }
            let layer = try Self.metadata(data, at: address)
            guard let bitmap = layer["LAYERBITMAP"].flatMap(Int.init), bitmap != 0 else { continue }
            let bytes = try Self.block(data, at: bitmap)
            guard !bytes.isEmpty else { continue }
            let image: CGImage
            if name == "BGLAYER", bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) {
                guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                      let template = CGImageSourceCreateImageAtIndex(source, 0, nil)
                else { throw Failure.unsupported }
                image = template
            } else {
                guard layer["LAYERPROTOCOL"] == nil || layer["LAYERPROTOCOL"] == "RATTA_RLE" else {
                    throw Failure.unsupported
                }
                image = try Self.decode(bytes, width: width, height: height)
            }
            context.draw(image, in: bounds)
        }
        guard let image = context.makeImage() else { throw Failure.invalid }
        return image
    }

    private static func integer(_ data: Data, at address: Int) throws -> Int {
        guard address >= 0, address <= data.count - 4 else { throw Failure.invalid }
        return data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: address, as: UInt32.self))) }
    }

    private static func block(_ data: Data, at address: Int) throws -> Data {
        let length = try integer(data, at: address)
        let start = address + 4
        guard length <= data.count - start else { throw Failure.invalid }
        return data.subdata(in: start..<(start + length))
    }

    private static func metadata(_ data: Data, at address: Int) throws -> [String: String] {
        let contents = String(decoding: try block(data, at: address), as: UTF8.self)
        return contents.matches(of: /<([^:<>]+):([^<>]+)>/).reduce(into: [:]) { fields, match in
            fields[String(match.1)] = String(match.2)
        }
    }

    private static let palette: [UInt8: UInt32] = [
        0x61: 0xff000000, 0x66: 0xff000000,
        0x63: 0xff808080, 0x67: 0xff808080, 0x9d: 0xff808080, 0x9e: 0xff808080,
        0x64: 0xffa9a9a9, 0x68: 0xffa9a9a9, 0xc9: 0xffa9a9a9, 0xca: 0xffa9a9a9,
        0x65: 0xffffffff
    ]

    private static func decode(_ bytes: Data, width: Int, height: Int) throws -> CGImage {
        guard bytes.count.isMultiple(of: 2) else { throw Failure.unsupported }
        let count = width * height
        var raster = Data(count: count * 4)
        try raster.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            let pixels = raw.bindMemory(to: UInt32.self)
            var position = 0
            var prefix: (color: UInt8, length: Int)?
            func write(_ color: UInt8, length: Int) throws {
                guard length <= count - position else { throw Failure.unsupported }
                if let pixel = palette[color] {
                    for offset in position..<(position + length) {
                        pixels[offset] = pixel.littleEndian
                    }
                }
                position += length
            }

            for offset in stride(from: 0, to: bytes.count, by: 2) {
                let color = bytes[offset]
                let length = Int(bytes[offset + 1])
                if let pending = prefix {
                    prefix = nil
                    if pending.color == color {
                        try write(color, length: pending.length + length + 1)
                        continue
                    }
                    try write(pending.color, length: pending.length)
                }
                switch length {
                case 255: try write(color, length: 16_384)
                case 128..<255: prefix = (color, ((length & 127) + 1) << 7)
                default: try write(color, length: length + 1)
                }
            }
            if let pending = prefix {
                var length = pending.length
                while length > count - position { length >>= 1 }
                try write(pending.color, length: length)
            }
            guard position == count else { throw Failure.unsupported }
        }
        guard let provider = CGDataProvider(data: raster as CFData),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { throw Failure.invalid }
        return image
    }
}
