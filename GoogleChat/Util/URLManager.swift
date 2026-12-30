import Foundation

/// 앱 전역에서 사용하는 서비스 URL, API 엔드포인트, 호스트 정책을 중앙 관리하는 네임스페이스
enum URLManager {
    /// Google Chat 웹뷰 탐색 및 인증·내부 호스트 정책 URL
    enum Web {
        static let home = URL(string: "https://chat.google.com/")!
        static let login = URL(string: "https://accounts.google.com/ServiceLogin?continue=https://chat.google.com/")!
        static let calendar = URL(string: "https://calendar.google.com/")!
        static let meetingRoom = URL(string: "https://devhub.chosun.com/")!

        /// 외부 브라우저로 보내지 않고 앱 내부에서 열어야 하는 호스트 목록
        static let internalHosts: Set<String> = [
            "chat.google.com",
            "accounts.google.com",
            "accounts.youtube.com",
            "myaccount.google.com",
            "consent.google.com",
            "ogs.google.com",
            "gsuite.google.com",
            "workspace.google.com",
            "calendar.google.com",
            "tasks.google.com",
            "keep.google.com",
            "contacts.google.com",
            "clients6.google.com",
            "apis.google.com",
            "devhub.chosun.com"
        ]

        /// Google 로그인/인증 흐름에 해당하는 호스트 목록
        static let authHosts: Set<String> = [
            "accounts.google.com",
            "accounts.youtube.com",
            "consent.google.com"
        ]
    }

    /// 사내 조직도 Google Sheets 시트 ID 및 CSV 내보내기 URL
    enum OrgChart {
        static let sheetId = "1hDCKUH7yM4xWWuVNjPMN1WG8-uN0Cpa1RnuuJ0tcTOU"
        static let companyGid = "0"
        static let deptGid = "1767351025"
        static let empGid = "572349351"

        static var htmlViewURL: URL? {
            URL(string: "https://docs.google.com/spreadsheets/d/\(sheetId)/htmlview")
        }

        static func csvCandidateURLs(gid: String, email: String) -> [URL] {
            let auQuery = email.isEmpty
                ? ""
                : "&authuser=\(email.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? email)"
            return [
                "https://docs.google.com/spreadsheets/d/\(sheetId)/export?format=csv&gid=\(gid)\(auQuery)",
                "https://docs.google.com/spreadsheets/d/\(sheetId)/gviz/tq?tqx=out:csv&gid=\(gid)\(auQuery)"
            ].compactMap(URL.init(string:))
        }
    }

    /// 날씨 조회(Open-Meteo) 및 IP 기반 보조 위치 조회 API URL
    enum Weather {
        static let ipWhoIs = URL(string: "https://ipwho.is/")!
        static let ipApiCo = URL(string: "https://ipapi.co/json/")!

        static func openMeteoForecast(latitude: Double, longitude: Double) -> URL? {
            URL(
                string: "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,weather_code&timezone=auto"
            )
        }
    }

    /// GitHub Releases 인앱 업데이트 확인 API URL
    enum Update {
        static func latestRelease(owner: String, repo: String) -> URL? {
            URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")
        }
    }
}
