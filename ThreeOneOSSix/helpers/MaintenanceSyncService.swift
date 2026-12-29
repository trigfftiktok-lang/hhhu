import Foundation
import SwiftUI

@MainActor
final class MaintenanceSyncService: ObservableObject {
    @Published private(set) var maintenance = RemoteMaintenanceState(enabled: false, message: "", version: nil)
    @Published private(set) var buttons: [RemoteFeatureButton] = []
    /// Includes hidden entries so the UI can decide section visibility.
    @Published private(set) var allButtons: [RemoteFeatureButton] = []
    @Published private(set) var gameFeatures: [RemoteGameFeature] = []
    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isSyncing = false
    @Published private(set) var stagedPackageName: String?

    private let session: URLSession
    private var pollTask: Task<Void, Never>?
    private var deviceToken: String?
    private var deviceTokenExpiry: Date?
    private let deviceID: String
    private let baseURL: URL
    private let fileManager = FileManager.default

    init(session: URLSession = .shared) {
        self.session = session
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: "ATHMaintenanceDeviceID"), !saved.isEmpty {
            deviceID = saved
        } else {
            let value = UUID().uuidString.lowercased()
            defaults.set(value, forKey: "ATHMaintenanceDeviceID")
            deviceID = value
        }
        deviceToken = defaults.string(forKey: "ATHMaintenanceDeviceToken")
        if let expiry = defaults.object(forKey: "ATHMaintenanceDeviceTokenExpiry") as? Date { deviceTokenExpiry = expiry }
        let configured = (Bundle.main.object(forInfoDictionaryKey: "ATHMaintenanceAPIBaseURL") as? String) ?? ""
        baseURL = URL(string: configured.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) ?? URL(string: "https://invalid.local")!
    }

    var isConfigured: Bool { baseURL.host != "invalid.local" }

    /// Game / feature section visibility driven by dashboard "Hide in app".
    /// Fail-open when the control plane is not configured or never synced.
    func isGameSectionVisible(_ key: String) -> Bool {
        guard isConfigured else { return true }
        guard lastSync != nil else { return true }
        if let button = allButtons.first(where: { $0.keyName == key }) {
            return !button.isHidden
        }
        // Known game keys removed from remote config → hide.
        if key == "free_fire" || key == "free_fire_max" {
            return false
        }
        return true
    }

    var visibleGameCount: Int {
        [isGameSectionVisible("free_fire"), isGameSectionVisible("free_fire_max")].filter { $0 }.count
    }


    var maintenanceSummary: String {
        maintenance.enabled ? (maintenance.message.isEmpty ? "Maintenance active" : maintenance.message) : "Online"
    }

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.syncNow()
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    func syncNow() async {
        guard isConfigured, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await ensureDeviceToken()
            var request = URLRequest(url: baseURL.appendingPathComponent("api/device/sync"))
            request.httpMethod = "POST"
            request.setValue("Bearer \(deviceToken ?? "")", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("{}".utf8)
            let (data, response) = try await session.data(for: request)
            try validate(response, data: data)
            let decoded = try JSONDecoder().decode(MaintenanceSyncResponse.self, from: data)
            maintenance = decoded.maintenance
            allButtons = decoded.buttons.sorted { $0.sortOrder < $1.sortOrder }
            buttons = allButtons.filter { !$0.isHidden }
            let nextFeatures = decoded.gameFeatures.filter { !$0.isHidden }.sorted { $0.sortOrder < $1.sortOrder }
            // Features removed/hidden on the website disappear from IPA UI and lose local "active" flags.
            // Applied game-container patches are NOT auto-restored (explicit Restore still required).
            let nextIds = Set(nextFeatures.map(\.id))
            let removedIds = Set(gameFeatures.map(\.id)).subtracting(nextIds)
            for id in removedIds {
                UserDefaults.standard.removeObject(forKey: "ATHFeatureActive.\(id)")
                UserDefaults.standard.removeObject(forKey: "ATHFeatureProject.\(id)")
            }
            gameFeatures = nextFeatures
            // Drop local copies of packages no longer published on the website
            // so LIVE CONFIGURATIONS does not keep showing removed remote files.
            pruneOrphanedRemotePackages(liveFeatures: nextFeatures)
            lastSync = Date()
            lastError = nil
            for command in decoded.commands { await handle(command) }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func ensureDeviceToken() async throws {
        if let deviceToken, let expiry = deviceTokenExpiry, expiry.timeIntervalSinceNow > 60, !deviceToken.isEmpty { return }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/device/register"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let body: [String: String] = [
            "device_id": deviceID,
            "device_name": AppInfo.displayMachineName,
            "app_version": appVersion,
            "platform": "iOS"
        ]
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        let registration = try JSONDecoder().decode(MaintenanceDeviceRegistration.self, from: data)
        deviceToken = registration.token
        deviceTokenExpiry = ISO8601DateFormatter().date(from: registration.expiresAt)
        UserDefaults.standard.set(registration.token, forKey: "ATHMaintenanceDeviceToken")
        if let deviceTokenExpiry { UserDefaults.standard.set(deviceTokenExpiry, forKey: "ATHMaintenanceDeviceTokenExpiry") }
    }

    private func handle(_ command: MaintenanceCommand) async {
        do {
            switch command.type {
            case "maintenance":
                if let value = command.payload["enabled"]?.boolValue { maintenance.enabled = value }
                if let value = command.payload["message"]?.stringValue { maintenance.message = value }
                if let value = command.payload["version"]?.stringValue { maintenance.version = value }
                try await acknowledge(command, status: "acked", message: maintenance.enabled ? "Maintenance enabled" : "Maintenance disabled")
            case "refresh_config", "button_refresh":
                try await acknowledge(command, status: "acked", message: "Config refreshed")
            case "patch_package":
                try await stagePackage(command)
                if command.payload["auto_apply"]?.boolValue == true {
                    try await applyStagedPackage(command)
                    try await acknowledge(command, status: "acked", message: "Package staged and applied into the target game container.")
                } else {
                    try await acknowledge(command, status: "acked", message: "Package staged in the mutable maintenance workspace.")
                }
                return
            case "restore_package":
                try await stagePackage(command)
                if command.payload["auto_restore"]?.boolValue == true {
                    try await restoreStagedPackage(command)
                    try await acknowledge(command, status: "acked", message: "Package staged and previous container state restored from receipt.")
                } else {
                    try await acknowledge(command, status: "acked", message: "Package staged in the mutable maintenance workspace.")
                }
                return
            default:
                throw SyncError.unsupportedCommand(command.type)
            }
            try await acknowledge(command, status: "acked", message: "Applied")
        } catch {
            try? await acknowledge(command, status: "failed", message: error.localizedDescription)
        }
    }

    private func stagePackage(_ command: MaintenanceCommand) async throws {
        // A signed app bundle is read-only at runtime. This client deliberately stages
        // the package into Application Support and never claims to rewrite its own bundle.
        guard let fileID = command.payload["file_id"]?.stringValue else { throw SyncError.missingFileID }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/device/file/\(fileID)"))
        request.httpMethod = "GET"
        request.setValue("Bearer \(deviceToken ?? "")", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        let workspace = try maintenanceWorkspace()
        let name = command.payload["name"]?.stringValue ?? "package-\(fileID).bin"
        let safeName = URL(fileURLWithPath: name).lastPathComponent.replacingOccurrences(of: "/", with: "_")
        let gameValue = command.payload["game"]?.stringValue?.lowercased() ?? ""
        let gameFolder: String?
        if gameValue.contains("max") {
            gameFolder = "FreeFireMax"
        } else if gameValue.contains("free fire") || gameValue == "freefire" {
            gameFolder = "FreeFire"
        } else {
            gameFolder = nil
        }
        let packageDirectory = gameFolder.map { workspace.appendingPathComponent($0, isDirectory: true) } ?? workspace
        try fileManager.createDirectory(at: packageDirectory, withIntermediateDirectories: true)
        let backup = workspace.appendingPathComponent("backups", isDirectory: true)
            .appendingPathComponent(gameFolder ?? "General", isDirectory: true)
        try fileManager.createDirectory(at: backup, withIntermediateDirectories: true)
        let destination = packageDirectory.appendingPathComponent(safeName)
        if fileManager.fileExists(atPath: destination.path) {
            let previous = backup.appendingPathComponent("\(safeName).\(Int(Date().timeIntervalSince1970)).bak")
            try fileManager.copyItem(at: destination, to: previous)
        }
        try data.write(to: destination, options: .atomic)
        stagedPackageName = safeName
    }

    private func applyStagedPackage(_ command: MaintenanceCommand) async throws {
        guard SandboxAccess.hasDirectFileAccessBackend else {
            throw SyncError.backendUnavailable
        }
        let workspace = try maintenanceWorkspace()
        let name = command.payload["name"]?.stringValue ?? "package.bin"
        let safeName = URL(fileURLWithPath: name).lastPathComponent.replacingOccurrences(of: "/", with: "_")
        let gameValue = command.payload["game"]?.stringValue?.lowercased() ?? ""
        let gameFolder: String?
        if gameValue.contains("max") {
            gameFolder = "FreeFireMax"
        } else if gameValue.contains("free fire") || gameValue == "freefire" {
            gameFolder = "FreeFire"
        } else {
            gameFolder = nil
        }
        let packageDirectory = gameFolder.map { workspace.appendingPathComponent($0, isDirectory: true) } ?? workspace
        let fileURL = packageDirectory.appendingPathComponent(safeName)
        guard fileManager.fileExists(atPath: fileURL.path) else {
            throw SyncError.missingFileID
        }
        let data = try Data(contentsOf: fileURL)
        let decoded = try PatchPackageCodec.decode(data, password: nil)
        _ = try DevicePatchService.apply(project: decoded.project)
        if let gameFolder {
            UserDefaults.standard.set(decoded.project.id.uuidString, forKey: "ATHGameActiveProject.\(gameFolder)")
            UserDefaults.standard.set(safeName, forKey: "ATHGameActivePackage.\(gameFolder)")
        }
        stagedPackageName = safeName
    }

    private func restoreStagedPackage(_ command: MaintenanceCommand) async throws {
        guard SandboxAccess.hasDirectFileAccessBackend else {
            throw SyncError.backendUnavailable
        }
        let gameValue = command.payload["game"]?.stringValue?.lowercased() ?? ""
        let gameFolder: String?
        if gameValue.contains("max") {
            gameFolder = "FreeFireMax"
        } else if gameValue.contains("free fire") || gameValue == "freefire" {
            gameFolder = "FreeFire"
        } else {
            gameFolder = nil
        }
        // Prefer explicit project_id from payload, else last active for that game
        let projectID: UUID?
        if let raw = command.payload["project_id"]?.stringValue {
            projectID = UUID(uuidString: raw)
        } else if let gameFolder, let raw = UserDefaults.standard.string(forKey: "ATHGameActiveProject.\(gameFolder)") {
            projectID = UUID(uuidString: raw)
        } else {
            projectID = nil
        }
        guard let projectID, let receipt = DevicePatchService.latestReceipt(projectID: projectID) else {
            throw SyncError.missingReceipt
        }
        try DevicePatchService.restore(receipt: receipt, allowChangedTargets: command.payload["allow_changed"]?.boolValue ?? false)
        if let gameFolder {
            UserDefaults.standard.removeObject(forKey: "ATHGameActiveProject.\(gameFolder)")
            UserDefaults.standard.removeObject(forKey: "ATHGameActivePackage.\(gameFolder)")
        }
    }

    
    func features(for game: String) -> [RemoteGameFeature] {
        let keys: Set<String>
        switch game.lowercased() {
        case "freefiremax", "free_fire_max", "free fire max":
            keys = ["free_fire_max", "freefiremax"]
        default:
            keys = ["free_fire", "freefire"]
        }
        return gameFeatures.filter { keys.contains($0.game.lowercased()) }
    }

    func isFeatureActive(_ featureId: String) -> Bool {
        UserDefaults.standard.bool(forKey: "ATHFeatureActive.\(featureId)")
    }

    func setFeatureActive(_ featureId: String, _ active: Bool) {
        UserDefaults.standard.set(active, forKey: "ATHFeatureActive.\(featureId)")
        objectWillChange.send()
    }

    /// Download (if needed), apply .5013 into the game container. Returns project id string.
    func applyRemoteFeature(_ feature: RemoteGameFeature) async throws -> String {
        guard SandboxAccess.hasDirectFileAccessBackend else { throw SyncError.backendUnavailable }
        try await ensureDeviceToken()
        let gameFolder = feature.game.lowercased().contains("max") ? "FreeFireMax" : "FreeFire"
        let fileURL = try await ensureLocalPackage(fileId: feature.fileId, name: feature.fileName ?? "\(feature.id).5013", gameFolder: gameFolder)
        let data = try Data(contentsOf: fileURL)
        let decoded = try PatchPackageCodec.decode(data, password: nil)
        _ = try DevicePatchService.apply(project: decoded.project)
        let projectId = decoded.project.id.uuidString
        UserDefaults.standard.set(projectId, forKey: "ATHFeatureProject.\(feature.id)")
        UserDefaults.standard.set(projectId, forKey: "ATHGameActiveProject.\(gameFolder)")
        UserDefaults.standard.set(fileURL.lastPathComponent, forKey: "ATHGameActivePackage.\(gameFolder)")
        setFeatureActive(feature.id, true)
        return projectId
    }

    func restoreRemoteFeature(_ feature: RemoteGameFeature) async throws {
        guard SandboxAccess.hasDirectFileAccessBackend else { throw SyncError.backendUnavailable }
        let gameFolder = feature.game.lowercased().contains("max") ? "FreeFireMax" : "FreeFire"
        let projectID: UUID?
        if let raw = UserDefaults.standard.string(forKey: "ATHFeatureProject.\(feature.id)") {
            projectID = UUID(uuidString: raw)
        } else if let raw = UserDefaults.standard.string(forKey: "ATHGameActiveProject.\(gameFolder)") {
            projectID = UUID(uuidString: raw)
        } else {
            projectID = nil
        }
        guard let projectID, let receipt = DevicePatchService.latestReceipt(projectID: projectID) else {
            throw SyncError.missingReceipt
        }
        try DevicePatchService.restore(receipt: receipt, allowChangedTargets: false)
        setFeatureActive(feature.id, false)
        UserDefaults.standard.removeObject(forKey: "ATHFeatureProject.\(feature.id)")
    }


    /// Deletes staged/downloaded packages under ATHMaintenance that are not in the live remote feature list.
    private func pruneOrphanedRemotePackages(liveFeatures: [RemoteGameFeature]) {
        let allowedByGame: [String: Set<String>] = {
            var map: [String: Set<String>] = ["FreeFire": [], "FreeFireMax": []]
            for feature in liveFeatures {
                let folder = feature.game.lowercased().contains("max") ? "FreeFireMax" : "FreeFire"
                var names = map[folder] ?? []
                if let fileName = feature.fileName, !fileName.isEmpty {
                    names.insert(URL(fileURLWithPath: fileName).lastPathComponent)
                }
                // Also allow id-based default download name
                names.insert("\(feature.id).5013")
                names.insert(feature.id)
                map[folder] = names
            }
            return map
        }()

        guard let root = try? maintenanceWorkspace() else { return }
        for (folder, allowed) in allowedByGame {
            let dir = root.appendingPathComponent(folder, isDirectory: true)
            guard let items = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for url in items {
                let name = url.lastPathComponent
                let base = url.deletingPathExtension().lastPathComponent
                let isPackage = url.pathExtension.lowercased() == "5013" || name.lowercased().hasSuffix(".5013")
                // Keep non-package sidecars; remove orphan packages only
                if isPackage || url.pathExtension.isEmpty {
                    if !allowed.contains(name) && !allowed.contains(base) {
                        try? fileManager.removeItem(at: url)
                    }
                }
            }
            // Previous backups named *.previous
            for url in items where url.lastPathComponent.hasSuffix(".previous") {
                let original = String(url.lastPathComponent.dropLast(".previous".count))
                let base = URL(fileURLWithPath: original).deletingPathExtension().lastPathComponent
                if !allowed.contains(original) && !allowed.contains(base) {
                    try? fileManager.removeItem(at: url)
                }
            }
        }

        // Clean ATHConfigurations staged copies for games when no live remote package matches
        if let support = try? fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false) {
            for folder in ["FreeFire", "FreeFireMax"] {
                let staged = support
                    .appendingPathComponent("ATHConfigurations/Staged/\(folder)", isDirectory: true)
                guard let items = try? fileManager.contentsOfDirectory(at: staged, includingPropertiesForKeys: nil) else { continue }
                let allowed = allowedByGame[folder] ?? []
                for url in items {
                    let name = url.lastPathComponent
                    let base = url.deletingPathExtension().lastPathComponent
                    if !allowed.contains(name) && !allowed.contains(base) {
                        try? fileManager.removeItem(at: url)
                    }
                }
            }
            // Packages folder: remove only files that look like former remote downloads
            // (same basename as a previously known feature) — leave manual imports alone
            // by only deleting when allowed set is the authority and name matched a removed remote.
            // Safer: do not touch ATHConfigurations/Packages here.
        }
    }

    private func ensureLocalPackage(fileId: String, name: String, gameFolder: String) async throws -> URL {
        let workspace = try maintenanceWorkspace()
        let dir = workspace.appendingPathComponent(gameFolder, isDirectory: true)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeName = URL(fileURLWithPath: name).lastPathComponent.replacingOccurrences(of: "/", with: "_")
        let destination = dir.appendingPathComponent(safeName)
        if fileManager.fileExists(atPath: destination.path) {
            return destination
        }
        guard let deviceToken else { throw SyncError.server("Not registered with control plane") }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/device/file/\(fileId)"))
        request.httpMethod = "GET"
        request.setValue("Bearer \(deviceToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        try data.write(to: destination, options: .atomic)
        return destination
    }


    private func maintenanceWorkspace() throws -> URL {
        let root = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("ATHMaintenance", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func acknowledge(_ command: MaintenanceCommand, status: String, message: String) async throws {
        guard let deviceToken else { return }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/device/ack"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(deviceToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["command_id": command.id, "status": status, "message": message])
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
    }

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw SyncError.server(message ?? "HTTP request failed")
        }
    }

    enum SyncError: LocalizedError {
        case server(String)
        case unsupportedCommand(String)
        case missingFileID
        case backendUnavailable
        case missingReceipt
        var errorDescription: String? {
            switch self {
            case .server(let message): return message
            case .unsupportedCommand(let type): return "Unsupported maintenance command: \(type)"
            case .missingFileID: return "Package command did not include a file ID"
            case .backendUnavailable: return "No direct container access backend on this device"
            case .missingReceipt: return "No patch receipt found for restore"
            }
        }
    }
}
