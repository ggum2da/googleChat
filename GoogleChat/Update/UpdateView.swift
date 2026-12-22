import SwiftUI

/// '최신버전 확인...' 메뉴 실행 시 표시되는 소프트웨어 업데이트 창 UI
struct UpdateView: View {
    @ObservedObject var updater: UpdaterService

    var body: some View {
        VStack(spacing: 16) {
            headerView

            Divider()

            contentView
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            footerView
        }
        .padding(20)
        .frame(width: 440, height: 320)
    }

    private var headerView: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 3) {
                Text("Google Chat 소프트웨어 업데이트")
                    .font(.headline)
                Text("현재 버전: v\(updater.currentVersion)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var contentView: some View {
        switch updater.phase {
        case .idle, .checking:
            VStack(spacing: 12) {
                ProgressView()
                Text("최신 버전을 확인하고 있습니다...")
                    .foregroundStyle(.secondary)
            }

        case .upToDate:
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.green)
                Text("최신 버전을 사용 중입니다.")
                    .font(.title3.weight(.semibold))
                Text("현재 설치된 Google Chat v\(updater.currentVersion)이(가) 최신 버전입니다.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

        case .available(let release):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("새 버전 v\(release.version) 사용 가능")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if let assetName = release.assetName {
                        Text(assetName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                ScrollView {
                    Text(release.releaseNotes)
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

        case .downloading(let progress):
            VStack(spacing: 12) {
                ProgressView(value: progress, total: 1.0)
                    .progressViewStyle(.linear)
                Text("업데이트 다운로드 중... \(Int(round(progress * 100)))%")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

        case .installing:
            VStack(spacing: 12) {
                ProgressView()
                Text("업데이트를 설치하고 앱을 재시작합니다...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

        case .error(let message):
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var footerView: some View {
        HStack {
            switch updater.phase {
            case .available(let release):
                Button("릴리즈 페이지 열기") {
                    updater.openReleasePage(release)
                }
                Spacer()
                Button("나중에") {
                    updater.closeUpdateWindow()
                }
                Button(release.downloadURL != nil ? "지금 업데이트 및 재시작" : "다운로드 페이지 열기") {
                    updater.startDownloadAndInstall(for: release)
                }
                .buttonStyle(.borderedProminent)

            case .downloading:
                Spacer()
                Button("취소") {
                    updater.cancelDownload()
                }

            case .error:
                Spacer()
                Button("다시 시도") {
                    updater.checkForUpdates(userInitiated: true)
                }
                Button("닫기") {
                    updater.closeUpdateWindow()
                }
                .buttonStyle(.borderedProminent)

            case .upToDate:
                if let latest = updater.latestRelease, latest.downloadURL != nil {
                    Button("최신 버전 재설치 (v\(latest.version))") {
                        updater.startDownloadAndInstall(for: latest)
                    }
                }
                Spacer()
                Button("확인") {
                    updater.closeUpdateWindow()
                }
                .buttonStyle(.borderedProminent)

            case .idle, .checking, .installing:
                Spacer()
                Button("닫기") {
                    updater.closeUpdateWindow()
                }
                .disabled(updater.phase == .installing)
            }
        }
    }
}
