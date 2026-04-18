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

    // Pre-computed for fast search/sort/grouping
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
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.streamURL = streamURL
        self.logoURL = logoURL
        self.groupTitle = groupTitle
        self.tvgID = tvgID
        self.tvgName = tvgName
        self.metadata = metadata

        self.nameLowercased = name.lowercased()
        let trimmed = groupTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        self.normalizedGroupTitle = trimmed.isEmpty ? "Ungrouped" : trimmed
    }
}
