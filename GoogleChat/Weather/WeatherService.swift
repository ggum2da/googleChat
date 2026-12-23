import CoreLocation
import Foundation
import SwiftUI

/// 시간대 구분 (낮: 06~15시, 오후 노을: 16~18시, 밤: 19~05시)
enum DayPeriod: String, CaseIterable, Identifiable {
    case day
    case afternoon
    case night

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .day: return "낮"
        case .afternoon: return "오후 (노을)"
        case .night: return "밤"
        }
    }

    static func current(for date: Date = Date()) -> DayPeriod {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 6..<16:
            return .day
        case 16..<19:
            return .afternoon
        default:
            return .night
        }
    }
}

/// 네비게이션 바 효과에 사용되는 날씨 상태
enum WeatherCondition: String, CaseIterable, Identifiable {
    case clear
    case cloudy
    case fog
    case rain
    case snow
    case thunderstorm

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .clear: return "맑음"
        case .cloudy: return "흐림"
        case .fog: return "안개"
        case .rain: return "비"
        case .snow: return "눈"
        case .thunderstorm: return "천둥번개"
        }
    }

    func symbolName(for period: DayPeriod) -> String {
        switch self {
        case .clear:
            switch period {
            case .day: return "sun.max.fill"
            case .afternoon: return "sun.horizon.fill"
            case .night: return "moon.stars.fill"
            }
        case .cloudy:
            return period == .night ? "cloud.moon.fill" : "cloud.fill"
        case .fog:
            return "cloud.fog.fill"
        case .rain:
            return period == .night ? "cloud.moon.rain.fill" : "cloud.rain.fill"
        case .snow:
            return "cloud.snow.fill"
        case .thunderstorm:
            return "cloud.bolt.rain.fill"
        }
    }
}

private struct OpenMeteoResponse: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double
        let weather_code: Int
    }
    let current: Current
}

private struct IPWhoIsResponse: Decodable {
    let success: Bool?
    let latitude: Double?
    let longitude: Double?
    let city: String?
    let region: String?
}

private struct IPApiCoResponse: Decodable {
    let latitude: Double?
    let longitude: Double?
    let city: String?
    let region: String?
}

/// `CoreLocation`으로 현재 위치를 조회하고 Open-Meteo API에서 실시간 날씨·기온을 가져오는 서비스
@MainActor
final class WeatherService: NSObject, ObservableObject {
    /// 위치·날씨 API 정보 조회 및 툴바 날씨 표시 활성화 여부
    @AppStorage("weatherInfoEnabled") var isWeatherInfoEnabled: Bool = true {
        didSet {
            objectWillChange.send()
            handleWeatherInfoEnabledChange()
        }
    }

    /// 네비게이션 바 날씨 애니메이션 효과 활성화 여부 (애니메이션/배경 효과 전용 ON/OFF)
    @AppStorage("weatherEffectEnabled") var isEnabled: Bool = true {
        didSet {
            objectWillChange.send()
            AnalyticsService.logWeatherToggle(enabled: isEnabled)
        }
    }

    /// 설정 창의 날씨 미리보기 선택값 (`"auto"`면 실제 현재 날씨 사용)
    @AppStorage("weatherPreviewCondition") var previewConditionRaw: String = "auto" {
        didSet {
            objectWillChange.send()
        }
    }

    /// 설정 창의 시간대 미리보기 선택값 (`"auto"`면 현재 시각 기준 사용)
    @AppStorage("weatherPreviewPeriod") var previewPeriodRaw: String = "auto" {
        didSet {
            objectWillChange.send()
        }
    }

    /// 현재 위치에서 조회된 실시간 날씨 상태
    @Published private(set) var liveCondition: WeatherCondition = .clear
    /// 현재 시각 기준 시간대
    @Published private(set) var livePeriod: DayPeriod = DayPeriod.current()
    /// 현재 위치의 섭씨 기온
    @Published private(set) var temperatureCelsius: Double?
    /// 역지오코딩으로 얻은 현재 도시/지역명
    @Published private(set) var locationName: String?
    /// macOS 위치 권한 상태
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    /// 날씨 API 요청 진행 중 여부
    @Published private(set) var isFetching: Bool = false

    /// 미리보기 설정을 반영해 최종적으로 화면에 표시할 날씨 상태
    var activeCondition: WeatherCondition {
        if previewConditionRaw != "auto" {
            if let preview = WeatherCondition(rawValue: previewConditionRaw) {
                return preview
            }
            if previewConditionRaw == "clearDay" || previewConditionRaw == "clearNight" {
                return .clear
            }
        }
        return liveCondition
    }

    var activePeriod: DayPeriod {
        if previewPeriodRaw != "auto", let preview = DayPeriod(rawValue: previewPeriodRaw) {
            return preview
        }
        return livePeriod
    }

    private let locationManager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var refreshTimer: Timer?
    private var lastCoordinate: CLLocationCoordinate2D?
    private var locationTimeoutTask: Task<Void, Never>?

    override init() {
        self.authorizationStatus = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// 날씨 정보 사용이 켜져 있을 때 위치 요청 및 30분 주기 갱신 타이머를 시작함
    func startIfNeeded() {
        livePeriod = DayPeriod.current()
        guard isWeatherInfoEnabled else { return }
        requestLocationAndRefresh()
        scheduleRefreshTimer()
    }

    /// 현재 위치와 날씨, 시간대를 즉시 새로고침함 (날씨 버튼 클릭 시 위치부터 재조회)
    func refreshNow(forceLocationUpdate: Bool = true) {
        livePeriod = DayPeriod.current()
        guard isWeatherInfoEnabled else { return }
        if forceLocationUpdate {
            lastCoordinate = nil
            requestLocationAndRefresh()
        } else if let coord = lastCoordinate {
            Task {
                await fetchWeather(latitude: coord.latitude, longitude: coord.longitude)
            }
        } else {
            requestLocationAndRefresh()
        }
    }

    private func handleWeatherInfoEnabledChange() {
        if isWeatherInfoEnabled {
            startIfNeeded()
        } else {
            refreshTimer?.invalidate()
            refreshTimer = nil
            locationTimeoutTask?.cancel()
            locationTimeoutTask = nil
            locationManager.stopUpdatingLocation()
        }
    }

    private func scheduleRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshNow(forceLocationUpdate: false)
            }
        }
    }

    private func requestLocationAndRefresh() {
        authorizationStatus = locationManager.authorizationStatus
        switch authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
            scheduleIPFallbackAfterTimeout()
        case .authorized, .authorizedAlways:
            locationManager.requestLocation()
            scheduleIPFallbackAfterTimeout()
        case .denied, .restricted:
            Task {
                await fetchLocationByIPAndUpdateWeather()
            }
        @unknown default:
            Task {
                await fetchLocationByIPAndUpdateWeather()
            }
        }
    }

    /// 유선 랜(이더넷) 등으로 `CoreLocation` 응답이 지연될 때 5초 후 IP 기반 위치 조회로 자동 전환함
    private func scheduleIPFallbackAfterTimeout() {
        locationTimeoutTask?.cancel()
        locationTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.lastCoordinate == nil {
                await self.fetchLocationByIPAndUpdateWeather()
            }
        }
    }

    /// Wi-Fi가 꺼진 유선 랜 환경 등에서 IP 기반 위치(위도·경도·도시)를 조회해 날씨를 업데이트함
    private func fetchLocationByIPAndUpdateWeather() async {
        var resolved = await queryIPWhoIs()
        if resolved == nil {
            resolved = await queryIPApiCo()
        }
        if let result = resolved {
            AnalyticsService.logWeatherLocationSource("ip_fallback")
            let coord = CLLocationCoordinate2D(latitude: result.latitude, longitude: result.longitude)
            lastCoordinate = coord
            if let city = result.city, !city.isEmpty {
                locationName = city
            }
            await fetchWeather(latitude: coord.latitude, longitude: coord.longitude)
        }
    }

    private func queryIPWhoIs() async -> (latitude: Double, longitude: Double, city: String?)? {
        guard let url = URL(string: "https://ipwho.is/") else { return nil }
        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            request.setValue("GoogleChat-macOS", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(IPWhoIsResponse.self, from: data)
            guard decoded.success != false,
                  let lat = decoded.latitude,
                  let lon = decoded.longitude else { return nil }
            let city = (decoded.city?.isEmpty == false) ? decoded.city : decoded.region
            return (lat, lon, city)
        } catch {
            return nil
        }
    }

    private func queryIPApiCo() async -> (latitude: Double, longitude: Double, city: String?)? {
        guard let url = URL(string: "https://ipapi.co/json/") else { return nil }
        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            request.setValue("GoogleChat-macOS", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(IPApiCoResponse.self, from: data)
            guard let lat = decoded.latitude, let lon = decoded.longitude else { return nil }
            let city = (decoded.city?.isEmpty == false) ? decoded.city : decoded.region
            return (lat, lon, city)
        } catch {
            return nil
        }
    }

    /// Open-Meteo API를 호출해 기온과 WMO 날씨 코드를 조회함
    private func fetchWeather(latitude: Double, longitude: Double) async {
        guard !isFetching else { return }
        isFetching = true
        defer { isFetching = false }

        let urlString =
            "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,weather_code&timezone=auto"
        guard let url = URL(string: urlString) else { return }

        do {
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            temperatureCelsius = decoded.current.temperature_2m
            liveCondition = Self.mapWeatherCode(decoded.current.weather_code)
            livePeriod = DayPeriod.current()
        } catch {
            // Keep previous/fallback weather state on transient network errors
        }
    }

    private func updateLocationName(for location: CLLocation) {
        geocoder.cancelGeocode()
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            let city = placemarks?.first?.locality ?? placemarks?.first?.administrativeArea
            Task { @MainActor in
                if let city, !city.isEmpty {
                    self?.locationName = city
                }
            }
        }
    }

    private static func mapWeatherCode(_ code: Int) -> WeatherCondition {
        switch code {
        case 0, 1:
            return .clear
        case 2, 3:
            return .cloudy
        case 45, 48:
            return .fog
        case 51...67, 80...82:
            return .rain
        case 71...77, 85, 86:
            return .snow
        case 95, 96, 99:
            return .thunderstorm
        default:
            return .clear
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension WeatherService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            guard self.isWeatherInfoEnabled else { return }
            if status == .authorized || status == .authorizedAlways {
                manager.requestLocation()
                self.scheduleIPFallbackAfterTimeout()
            } else if status == .denied || status == .restricted {
                self.locationTimeoutTask?.cancel()
                await self.fetchLocationByIPAndUpdateWeather()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coord = location.coordinate
        Task { @MainActor in
            self.locationTimeoutTask?.cancel()
            self.lastCoordinate = coord
            AnalyticsService.logWeatherLocationSource("gps")
            self.updateLocationName(for: location)
            await self.fetchWeather(latitude: coord.latitude, longitude: coord.longitude)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.locationTimeoutTask?.cancel()
            if self.lastCoordinate == nil && self.isWeatherInfoEnabled {
                await self.fetchLocationByIPAndUpdateWeather()
            }
        }
    }
}
