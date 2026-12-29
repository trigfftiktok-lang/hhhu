import Foundation

enum MaintenanceJSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: MaintenanceJSONValue])
    case array([MaintenanceJSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null; return }
        if let value = try? container.decode(Bool.self) { self = .bool(value); return }
        if let value = try? container.decode(Double.self) { self = .number(value); return }
        if let value = try? container.decode(String.self) { self = .string(value); return }
        if let value = try? container.decode([String: MaintenanceJSONValue].self) { self = .object(value); return }
        if let value = try? container.decode([MaintenanceJSONValue].self) { self = .array(value); return }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    var stringValue: String? { if case .string(let value) = self { return value }; return nil }
    var boolValue: Bool? { if case .bool(let value) = self { return value }; return nil }
}

struct RemoteMaintenanceState: Codable, Equatable {
    var enabled: Bool
    var message: String
    var version: String?

    enum CodingKeys: String, CodingKey {
        case enabled, message, version
    }

    init(enabled: Bool, message: String, version: String? = nil) {
        self.enabled = enabled
        self.message = message
        self.version = version
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let boolValue = try? container.decode(Bool.self, forKey: .enabled) {
            enabled = boolValue
        } else if let intValue = try? container.decode(Int.self, forKey: .enabled) {
            enabled = intValue != 0
        } else if let doubleValue = try? container.decode(Double.self, forKey: .enabled) {
            enabled = doubleValue != 0
        } else {
            enabled = false
        }
        message = (try? container.decode(String.self, forKey: .message)) ?? ""
        version = try? container.decodeIfPresent(String.self, forKey: .version)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(message, forKey: .message)
        try container.encodeIfPresent(version, forKey: .version)
    }
}

struct RemoteFeatureButton: Codable, Identifiable, Equatable {
    var keyName: String
    var displayName: String
    var icon: String?
    var action: String
    var sortOrder: Int
    var hidden: Int

    var id: String { keyName }
    var isHidden: Bool { hidden != 0 }

    enum CodingKeys: String, CodingKey {
        case keyName = "key_name"
        case displayName = "display_name"
        case icon, action
        case sortOrder = "sort_order"
        case hidden
    }
}

struct MaintenanceCommand: Codable, Identifiable, Equatable {
    var id: String
    var type: String
    var payload: [String: MaintenanceJSONValue]
}

struct MaintenanceSyncResponse: Codable {
    var serverTime: String?
    var maintenance: RemoteMaintenanceState
    var buttons: [RemoteFeatureButton]
    var gameFeatures: [RemoteGameFeature]
    var commands: [MaintenanceCommand]

    enum CodingKeys: String, CodingKey {
        case serverTime = "server_time"
        case maintenance, buttons, commands
        case gameFeatures = "game_features"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        serverTime = try container.decodeIfPresent(String.self, forKey: .serverTime)
        maintenance = try container.decode(RemoteMaintenanceState.self, forKey: .maintenance)
        buttons = (try? container.decode([RemoteFeatureButton].self, forKey: .buttons)) ?? []
        gameFeatures = (try? container.decode([RemoteGameFeature].self, forKey: .gameFeatures)) ?? []
        commands = (try? container.decode([MaintenanceCommand].self, forKey: .commands)) ?? []
    }
}


struct RemoteGameFeature: Codable, Identifiable, Equatable {
    var id: String
    var displayName: String
    var game: String
    var fileId: String
    var fileName: String?
    var fileSize: Int?
    var sortOrder: Int
    var hidden: Int

    var isHidden: Bool { hidden != 0 }

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case game
        case fileId = "file_id"
        case fileName = "file_name"
        case fileSize = "file_size"
        case sortOrder = "sort_order"
        case hidden
    }
}


struct MaintenanceDeviceRegistration: Codable {
    var token: String
    var expiresAt: String
    var deviceID: String

    enum CodingKeys: String, CodingKey {
        case token
        case expiresAt = "expires_at"
        case deviceID = "device_id"
    }
}
