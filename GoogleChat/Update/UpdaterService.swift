import AppKit
import Foundation
import SwiftUI

/// GitHub Releases API에서 파싱한 최신 배포 버전 정보
struct AppReleaseInfo: Equatable {
    let version: String
    let tagName: String
    let releaseNotes: String
    let htmlURL: URL
    let downloadURL: URL?
    let assetName: String?
}

/// 인앱 업데이트 진행 상태
enum UpdatePhase: Equatable {
    case idle
    case checking
    case upToDate
    case available(AppReleaseInfo)
    case downloading(progress: Double)
    case installing
    case error(String)
}

private struct GitHubReleaseDTO: Decodable {
    struct AssetDTO: Decodable {
        let name: String
        let browser_download_url: String
    }

    let tag_name: String
    let name: String?
    let body: String?
    let html_url: String
    let draft: Bool?
    let prerelease: Bool?
    let assets: [AssetDTO]
}

/// GitHub Releases를 조회해 새 버전을 확인하고, `.dmg`/`.zip` 다운로드·앱 교체·재실행을 수행하는 업데이터
@MainActor
final class UpdaterService: NSObject, ObservableObject {
    static let githubOwner = "ggum2da"
    static let githubRepo = "googleChat"

    /// 현재 업데이트 상태
    @Published private(set) var phase: UpdatePhase = .idle
    /// 새 버전 업데이트 존재 여부 (좌상단 툴바 업데이트 아이콘 표시용)
    @Published private(set) var hasAvailableUpdate: Bool = false
    /// GitHub에서 조회한 최신 릴리즈 정보 (최신 버전 강제 재설치에도 사용)
    @Published private(set) var latestRelease: AppReleaseInfo?

    /// 감지된 최신 버전 문자열
    var availableVersion: String? {
        activeRelease?.version
    }

    /// `Info.plist`에 기록된 현재 앱 마케팅 버전 (예: `"1.1.0"`)
    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var updateWindow: NSWindow?
    private var downloadTask: URLSessionDownloadTask?
    private lazy var downloadSession: URLSession = {
        URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    }()
    private var activeRelease: AppReleaseInfo?
    private var lastDidResignActiveAt: Date?

    /// 백그라운드 전환 시점을 기록함
    func handleDidEnterBackground() {
        lastDidResignActiveAt = Date()
    }

    /// 백그라운드에서 포그라운드로 복귀 시, 백그라운드로 나간 지 1시간(3600초) 이상 경과한 경우에만 업데이트를 확인함
    func handleDidBecomeForeground() {
        guard let resignAt = lastDidResignActiveAt else { return }
        lastDidResignActiveAt = nil
        if Date().timeIntervalSince(resignAt) >= 3600 {
            checkForUpdatesSilently()
        }
    }

    /// Cold/Warm Start 또는 1시간 이상 백그라운드 후 복귀 시 창을 띄우지 않고 조용히 최신 버전을 확인함
    func checkForUpdatesSilently() {
        if case .downloading = phase { return }
        if case .installing = phase { return }
        if case .checking = phase { return }

        Task {
            await performCheck(userInitiated: false)
        }
    }

    /// GitHub Releases 최신 릴리즈를 확인하고 필요 시 업데이트 창을 띄움
    func checkForUpdates(userInitiated: Bool) {
        if case .downloading = phase {
            showUpdateWindow()
            return
        }
        if case .installing = phase {
            showUpdateWindow()
            return
        }

        phase = .checking
        if userInitiated {
            showUpdateWindow()
        }

        Task {
            await performCheck(userInitiated: userInitiated)
        }
    }

    /// 선택한 릴리즈의 `.dmg`/`.zip` 에셋 다운로드를 시작함
    func startDownloadAndInstall(for release: AppReleaseInfo) {
        guard let downloadURL = release.downloadURL else {
            NSWorkspace.shared.open(release.htmlURL)
            return
        }

        activeRelease = release
        AnalyticsService.logUpdateInstall(action: "started", version: release.version)
        phase = .downloading(progress: 0)
        downloadTask?.cancel()
        let task = downloadSession.downloadTask(with: downloadURL)
        downloadTask = task
        task.resume()
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        if let release = activeRelease {
            AnalyticsService.logUpdateInstall(action: "cancelled", version: release.version)
            phase = hasAvailableUpdate ? .available(release) : .upToDate
        } else {
            phase = .idle
        }
    }

    func openReleasePage(_ release: AppReleaseInfo) {
        NSWorkspace.shared.open(release.htmlURL)
    }

    func showUpdateWindow() {
        NSApp.activate(ignoringOtherApps: true)

        if let window = updateWindow {
            window.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: UpdateView(updater: self))
        let window = NSWindow(contentViewController: hosting)
        window.title = "소프트웨어 업데이트"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 440, height: 320))
        window.center()
        window.makeKeyAndOrderFront(nil)
        updateWindow = window
    }

    func closeUpdateWindow() {
        updateWindow?.close()
    }

    private func performCheck(userInitiated: Bool) async {
        let urlString = "https://api.github.com/repos/\(Self.githubOwner)/\(Self.githubRepo)/releases/latest"
        guard let url = URL(string: urlString) else {
            phase = .error("업데이트 확인 URL이 올바르지 않습니다.")
            return
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("GoogleChat-macOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 404 {
                    if userInitiated {
                        phase = .upToDate
                    } else {
                        phase = .idle
                    }
                    return
                }
                guard (200..<300).contains(http.statusCode) else {
                    let message = "업데이트 서버 응답 오류 (HTTP \(http.statusCode))"
                    phase = .error(message)
                    AnalyticsService.logUpdateCheck(result: "error", userInitiated: userInitiated)
                    AnalyticsService.logUpdateError(stage: "check", message: message)
                    return
                }
            }

            let dto = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
            let remoteVersion = Self.normalizeVersion(dto.tag_name)

            let preferredAsset =
                dto.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") })
                ?? dto.assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })

            let info = AppReleaseInfo(
                version: remoteVersion,
                tagName: dto.tag_name,
                releaseNotes: (dto.body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? dto.body!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : "새로운 버전(\(remoteVersion))이 출시되었습니다.",
                htmlURL: URL(string: dto.html_url) ?? url,
                downloadURL: preferredAsset.flatMap { URL(string: $0.browser_download_url) },
                assetName: preferredAsset?.name
            )
            latestRelease = info

            guard Self.isVersion(remoteVersion, newerThan: currentVersion) else {
                hasAvailableUpdate = false
                phase = userInitiated ? .upToDate : .idle
                AnalyticsService.logUpdateCheck(result: "up_to_date", userInitiated: userInitiated)
                return
            }

            activeRelease = info
            hasAvailableUpdate = true
            phase = .available(info)
            AnalyticsService.logUpdateCheck(result: "available", userInitiated: userInitiated)
            if userInitiated {
                showUpdateWindow()
            }
        } catch {
            AnalyticsService.logUpdateCheck(result: "error", userInitiated: userInitiated)
            AnalyticsService.logUpdateError(stage: "check", message: error.localizedDescription)
            if userInitiated {
                phase = .error("업데이트 확인 실패: \(error.localizedDescription)")
            } else {
                phase = .idle
            }
        }
    }

    private func handleDownloadedFile(at tempFileURL: URL) async {
        phase = .installing

        let fileName = activeRelease?.assetName?.lowercased() ?? ""
        let ext = fileName.hasSuffix(".zip") ? "zip" : "dmg"
        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GoogleChatUpdate-\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            let archiveURL = workDir.appendingPathComponent("update.\(ext)")
            try FileManager.default.moveItem(at: tempFileURL, to: archiveURL)

            let stagedAppURL = try await Task.detached(priority: .userInitiated) {
                try Self.extractAppBundle(from: archiveURL, workDir: workDir, isZip: ext == "zip")
            }.value

            let targetAppURL = Bundle.main.bundleURL
            try launchReplacerAndTerminate(stagedAppURL: stagedAppURL, targetAppURL: targetAppURL, workDir: workDir)
        } catch {
            try? FileManager.default.removeItem(at: workDir)
            AnalyticsService.logUpdateError(stage: "install", message: error.localizedDescription)
            phase = .error("업데이트 설치 실패: \(error.localizedDescription)")
        }
    }

    nonisolated private static func extractAppBundle(from archiveURL: URL, workDir: URL, isZip: Bool) throws -> URL {
        let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        if isZip {
            try runTool("/usr/bin/ditto", arguments: ["-xk", archiveURL.path, extractDir.path])
        } else {
            let mountDir = workDir.appendingPathComponent("mount", isDirectory: true)
            try FileManager.default.createDirectory(at: mountDir, withIntermediateDirectories: true)
            try runTool(
                "/usr/bin/hdiutil",
                arguments: ["attach", archiveURL.path, "-nobrowse", "-readonly", "-mountpoint", mountDir.path]
            )
            defer {
                _ = try? runTool("/usr/bin/hdiutil", arguments: ["detach", mountDir.path, "-quiet"])
            }

            let items = try FileManager.default.contentsOfDirectory(at: mountDir, includingPropertiesForKeys: nil)
            guard let appInDMG = items.first(where: { $0.pathExtension.lowercased() == "app" }) else {
                throw NSError(
                    domain: "UpdaterService",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "DMG 이미지에서 .app 번들을 찾을 수 없습니다."]
                )
            }
            let copiedApp = extractDir.appendingPathComponent(appInDMG.lastPathComponent)
            try runTool("/usr/bin/ditto", arguments: [appInDMG.path, copiedApp.path])
        }

        let enumerator = FileManager.default.enumerator(
            at: extractDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        while let item = enumerator?.nextObject() as? URL {
            if item.pathExtension.lowercased() == "app" {
                return item
            }
        }

        throw NSError(
            domain: "UpdaterService",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "업데이트 패키지에서 앱을 찾을 수 없습니다."]
        )
    }

    nonisolated private static func runTool(_ path: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let msg = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NSError(
                domain: "UpdaterService",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: msg.isEmpty ? "명령 실행 실패 (\(path))" : msg]
            )
        }
    }

    /// 앱 종료 후 새 `.app`으로 덮어쓰고 재실행하는 셸 스크립트를 백그라운드에서 실행한 뒤 현재 앱을 종료함
    private func launchReplacerAndTerminate(stagedAppURL: URL, targetAppURL: URL, workDir: URL) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let scriptURL = workDir.appendingPathComponent("install_update.sh")

        let stagedPath = shellEscaped(stagedAppURL.path)
        let targetPath = shellEscaped(targetAppURL.path)
        let workPath = shellEscaped(workDir.path)

        let script = """
        #!/bin/sh
        PID=\(pid)
        while kill -0 "$PID" 2>/dev/null; do
          sleep 0.2
        done
        rm -rf \(targetPath)
        /usr/bin/ditto \(stagedPath) \(targetPath)
        /usr/bin/xattr -cr \(targetPath) 2>/dev/null || true
        rm -rf \(workPath)
        /usr/bin/open -n \(targetPath)
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [scriptURL.path]
        try process.run()

        NSApp.terminate(nil)
    }

    private func shellEscaped(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func normalizeVersion(_ tag: String) -> String {
        var trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("v") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    private static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let leftParts = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let rightParts = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(leftParts.count, rightParts.count)

        for i in 0..<count {
            let l = i < leftParts.count ? leftParts[i] : 0
            let r = i < rightParts.count ? rightParts[i] : 0
            if l != r {
                return l > r
            }
        }
        return false
    }
}

// MARK: - URLSessionDownloadDelegate

extension UpdaterService: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            self.phase = .downloading(progress: progress)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let tempCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("GoogleChatDownload-\(UUID().uuidString)")
        do {
            try FileManager.default.copyItem(at: location, to: tempCopy)
            Task { @MainActor in
                await self.handleDownloadedFile(at: tempCopy)
            }
        } catch {
            Task { @MainActor in
                self.phase = .error("다운로드 파일 저장 실패: \(error.localizedDescription)")
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        Task { @MainActor in
            self.phase = .error("다운로드 실패: \(error.localizedDescription)")
        }
    }
}
