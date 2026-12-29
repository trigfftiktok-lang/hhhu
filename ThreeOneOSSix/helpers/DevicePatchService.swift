import Foundation

enum DevicePatchService {
    // Serialize transactions, including container resolution and journal updates.
    // Different detail screens can otherwise patch the same target concurrently.
    private static let transactionLock = NSRecursiveLock()

    @MainActor
    static func apply(
        project: PatchProject,
        progress: ((PatchTransactionProgress) -> Void)? = nil
    ) throws -> PatchTransactionReceipt {
        transactionLock.lock()
        defer { transactionLock.unlock() }
        let backupRoot = try PatchProjectLibrary.backupRootURL()
        let bundleIDs = orderedBundleIdentifiers(in: project)

        // AirLift path: when connected on versions that require it, stage and push via tunnel
        if SandboxAccess.needsAirLift, AirLiftService.shared.isConnected {
            return try airLiftApply(project: project, backupRoot: backupRoot, progress: progress)
        }

        return try withResolvedContainers(
            bundleIDs: bundleIDs,
            phase: "apply",
            progress: { completed, total, bundleID in
                progress?(PatchTransactionProgress(
                    stage: .resolvingContainers,
                    completedUnits: completed,
                    totalUnits: total,
                    completedBytes: 0,
                    totalBytes: 0,
                    currentFile: project.isPrivate ? nil : bundleID,
                    currentFileBytes: 0,
                    currentFileTotalBytes: 0
                ))
            }
        ) { roots in
            return try PatchTransaction.apply(
                project: project,
                backupRoot: backupRoot,
                containerResolver: { bundleID in
                    guard let root = roots[bundleID] else {
                        throw PatchPackageError.targetAppUnavailable(bundleID)
                    }
                    return root
                },
                progress: progress,
                backupCenter: .shared
            )
        }
    }

    @MainActor
    static func restore(
        receipt: PatchTransactionReceipt,
        allowChangedTargets: Bool = false,
        progress: ((PatchTransactionProgress) -> Void)? = nil
    ) throws {
        transactionLock.lock()
        defer { transactionLock.unlock() }
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)

        if SandboxAccess.needsAirLift, AirLiftService.shared.isConnected {
            try airLiftRestore(receipt: receipt, progress: progress)
            return
        }

        try withResolvedContainers(bundleIDs: bundleIDs, phase: "restore") { roots in
            try PatchTransaction.restore(
                receipt: receipt,
                allowChangedTargets: allowChangedTargets,
                containerResolver: { bundleID in
                    guard let root = roots[bundleID] else {
                        throw PatchPackageError.targetAppUnavailable(bundleID)
                    }
                    return root
                },
                progress: progress
            )
        }
    }

    // MARK: - AirLift apply / restore (versions that need pairing)

    @MainActor
    private static func airLiftApply(
        project: PatchProject,
        backupRoot: URL,
        progress: ((PatchTransactionProgress) -> Void)?
    ) throws -> PatchTransactionReceipt {
        guard AirLiftService.shared.hasPairing else { throw AirLiftError.pairingMissing }
        let freeFireBundles: Set<String> = ["com.dts.freefireth", "com.dts.freefiremax"]
        let targetBundles = project.allBundleIdentifiers.filter { freeFireBundles.contains($0) }
        guard !targetBundles.isEmpty else {
            throw AirLiftError.unavailable
        }

        // Stage replacement files by their relative directory and push via AirLift
        var staged: [String: URL] = [:]
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("airlift-patch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        for rule in project.rules where freeFireBundles.contains(rule.bundleID) {
            let relative = rule.relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let components = relative.split(separator: "/").map(String.init)
            guard let filename = components.last else { continue }
            let dirComponents = components.dropLast()
            let stagingDir = dirComponents.reduce(tempRoot) { $0.appendingPathComponent($1) }
            try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let dest = stagingDir.appendingPathComponent(filename)
            try rule.replacementData.write(to: dest)
            let key = dirComponents.joined(separator: "/")
            staged[key] = stagingDir
        }

        // Prefer known container path if previously resolved; otherwise write under Documents as fallback
        for (relativeDir, stagingURL) in staged {
            let targetPath: String
            if let known = UserDefaults.standard.string(forKey: "airlift.freefire.container"), !known.isEmpty {
                targetPath = known.hasSuffix("/") ? known + relativeDir : known + "/" + relativeDir
            } else {
                targetPath = "/var/mobile/Documents/ATH_ELITE/" + relativeDir
            }
            // Fire the write (AirLiftService handles tunnel preflight)
            AirLiftService.shared.writeDirectory(from: stagingURL, to: targetPath)
        }

        // Minimal receipt so caller can continue (full journal not available on AirLift)
        let transactionID = UUID()
        let journalURL = backupRoot.appendingPathComponent("airlift-\(transactionID.uuidString).plist")
        return PatchTransactionReceipt(id: transactionID, projectID: project.id, journalURL: journalURL)
    }

    @MainActor
    private static func airLiftRestore(
        receipt: PatchTransactionReceipt,
        progress: ((PatchTransactionProgress) -> Void)?
    ) throws {
        guard AirLiftService.shared.hasPairing else { throw AirLiftError.pairingMissing }
        // Best-effort restore on AirLift: limited because we cannot read existing container contents.
        // If a known container path exists, push a marker so the user or game can reset.
        if let known = UserDefaults.standard.string(forKey: "airlift.freefire.container"), !known.isEmpty {
            let marker = FileManager.default.temporaryDirectory.appendingPathComponent("airlift-restore-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: marker) }
            AirLiftService.shared.writeDirectory(from: marker, to: known)
        }
    }

    static func inspectRestore(receipt: PatchTransactionReceipt) throws -> PatchRestoreInspection {
        transactionLock.lock()
        defer { transactionLock.unlock() }
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
        return try withResolvedContainers(bundleIDs: bundleIDs, phase: "inspect-restore") { roots in
            try PatchTransaction.inspectRestore(
                receipt: receipt,
                containerResolver: { bundleID in
                    guard let root = roots[bundleID] else {
                        throw PatchPackageError.targetAppUnavailable(bundleID)
                    }
                    return root
                }
            )
        }
    }

    static func resetToAppliedState(
        receipt: PatchTransactionReceipt,
        project: PatchProject,
        progress: ((PatchTransactionProgress) -> Void)? = nil
    ) throws {
        transactionLock.lock()
        defer { transactionLock.unlock() }
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
        try withResolvedContainers(bundleIDs: bundleIDs, phase: "reset") { roots in
            try PatchTransaction.resetToAppliedState(
                receipt: receipt,
                fallbackProject: project,
                containerResolver: { bundleID in
                    guard let root = roots[bundleID] else {
                        throw PatchPackageError.targetAppUnavailable(bundleID)
                    }
                    return root
                },
                progress: progress
            )
        }
    }

    static func latestReceipt(projectID: UUID) -> PatchTransactionReceipt? {
        transactionLock.lock()
        defer { transactionLock.unlock() }
        guard let backupRoot = try? PatchProjectLibrary.backupRootURL() else { return nil }
        return PatchTransaction.latestReceipt(projectID: projectID, backupRoot: backupRoot)
    }

    private static func orderedBundleIdentifiers(in project: PatchProject) -> [String] {
        project.allBundleIdentifiers
    }

    private static func withResolvedContainers<T>(
        bundleIDs: [String],
        phase: String,
        progress: ((Int, Int, String) -> Void)? = nil,
        operation: ([String: URL]) throws -> T
    ) throws -> T {
        guard SandboxAccess.hasDirectFileAccessBackend else { throw AirLiftError.unavailable }
        let startedAt = DispatchTime.now().uptimeNanoseconds
        var roots: [String: URL] = [:]
        var grants: [Int64] = []
        var grantedPaths = Set<String>()
        var grantFailures: [String: Int64] = [:]
        defer {
            for grant in grants { SandboxAccess.release(grant) }
            log("patch.\(phase): total device transaction \(elapsedMilliseconds(since: startedAt)) ms")
        }

        func retainAccess(to path: String) {
            let canonicalPath = PatchPathValidator.canonicalFileURL(
                URL(fileURLWithPath: path, isDirectory: true)
            ).path
            guard !grantedPaths.contains(canonicalPath) else { return }
            // Cache validation can need access before it can stat the container.
            // Retain that same token through the transaction instead of granting twice.
            let grant = SandboxAccess.grant(path: path, writable: true)
            if grant >= 0 {
                grantedPaths.insert(canonicalPath)
                grants.append(grant)
                grantFailures.removeValue(forKey: canonicalPath)
            } else {
                grantFailures[canonicalPath] = grant
            }
        }

        for bundleID in bundleIDs {
            let resolveStartedAt = DispatchTime.now().uptimeNanoseconds
            guard let path = ContainerStore.resolveAppContainerPath(
                bundleID: bundleID,
                prepareAccess: { retainAccess(to: $0) }
            ),
                  ContainerStore.isApplicationContainerPath(path) else {
                log("patch.\(phase): container resolution failed for \(bundleID) after \(elapsedMilliseconds(since: resolveStartedAt)) ms")
                throw PatchPackageError.targetAppUnavailable(bundleID)
            }
            retainAccess(to: path)
            let canonicalPath = PatchPathValidator.canonicalFileURL(
                URL(fileURLWithPath: path, isDirectory: true)
            ).path
            // Kernel and legacy backends do not issue extension handles.
            // worse_query does, and its write probe must pass before any write.
            if SandboxAccess.backend == .worseQuery,
               let code = grantFailures[canonicalPath] {
                throw GrantFailure.denied(
                    code: code,
                    backend: SandboxAccess.backend.displayName,
                    appGroupMissing: !SandboxAccess.hasAppGroup
                )
            }
            roots[bundleID] = PatchPathValidator.canonicalFileURL(URL(fileURLWithPath: path, isDirectory: true))
            progress?(roots.count, bundleIDs.count, bundleID)
            log("patch.\(phase): resolved \(bundleID) in \(elapsedMilliseconds(since: resolveStartedAt)) ms")
        }
        log("patch.\(phase): resolved \(roots.count) container(s) in \(elapsedMilliseconds(since: startedAt)) ms")
        let operationStartedAt = DispatchTime.now().uptimeNanoseconds
        defer {
            log("patch.\(phase): file transaction \(elapsedMilliseconds(since: operationStartedAt)) ms")
        }
        return try operation(roots)
    }

    private static func elapsedMilliseconds(since startedAt: UInt64) -> String {
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000
        return String(format: "%.0f", elapsed)
    }
}
