import CryptoKit
import Foundation

public struct Channel: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var streamURL: URL
    public var logoURL: URL?
    public var groupTitle: String
    public var tvgID: String?
    public var tvgName: String?
    public var metadata: [String: String]
    public var httpHeaders: [String: String]

    // Pre-computed for fast search/sort/grouping — not encoded
    public private(set) var nameLowercased: String
    public private(set) var normalizedGroupTitle: String

    public init(
        id: UUID = UUID(),
        name: String,
        streamURL: URL,
        logoURL: URL? = nil,
        groupTitle: String = "Ungrouped",
        tvgID: String? = nil,
        tvgName: String? = nil,
        metadata: [String: String] = [:],
        httpHeaders: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.streamURL = streamURL
        self.logoURL = logoURL
        self.groupTitle = groupTitle
        self.tvgID = tvgID
        self.tvgName = tvgName
        self.metadata = metadata
        self.httpHeaders = httpHeaders

        nameLowercased = name.lowercased()
        let trimmed = groupTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        normalizedGroupTitle = trimmed.isEmpty ? "Ungrouped" : trimmed
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, streamURL, logoURL, groupTitle, tvgID, tvgName, metadata, httpHeaders
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: container.decode(UUID.self, forKey: .id),
            name: container.decode(String.self, forKey: .name),
            streamURL: container.decode(URL.self, forKey: .streamURL),
            logoURL: container.decodeIfPresent(URL.self, forKey: .logoURL),
            groupTitle: container.decodeIfPresent(String.self, forKey: .groupTitle) ?? "Ungrouped",
            tvgID: container.decodeIfPresent(String.self, forKey: .tvgID),
            tvgName: container.decodeIfPresent(String.self, forKey: .tvgName),
            metadata: container.decodeIfPresent([String: String].self, forKey: .metadata) ?? [:],
            httpHeaders: container.decodeIfPresent([String: String].self, forKey: .httpHeaders) ?? [:]
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(streamURL, forKey: .streamURL)
        try container.encodeIfPresent(logoURL, forKey: .logoURL)
        try container.encode(groupTitle, forKey: .groupTitle)
        try container.encodeIfPresent(tvgID, forKey: .tvgID)
        try container.encodeIfPresent(tvgName, forKey: .tvgName)
        if !metadata.isEmpty {
            try container.encode(metadata, forKey: .metadata)
        }
        if !httpHeaders.isEmpty {
            try container.encode(httpHeaders, forKey: .httpHeaders)
        }
    }

    public static func stableID(sourceID: UUID, identity: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data("\(sourceID.uuidString)|\(identity)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
