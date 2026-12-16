import CoreLocation
import Foundation
import SwiftUI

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

@MainActor
final class WeatherService: NSObject, ObservableObject {
    @AppStorage("weatherEffectEnabled") var isEnabled: Bool = true {
        didSet {
            objectWillChange.send()
            handleEnabledChange()
        }
    }

    @AppStorage("weatherPreviewCondition") var previewConditionRaw: String = "auto" {
        didSet {
            objectWillChange.send()
        }
    }

    @AppStorage("weatherPreviewPeriod") var previewPeriodRaw: String = "auto" {
        didSet {
            objectWillChange.send()
        }
    }

    @Published private(set) var liveCondition: WeatherCondition = .clear
    @Published private(set) var livePeriod: DayPeriod = DayPeriod.current()
    @Published private(set) var temperatureCelsius: Double?
    @Published private(set) var locationName: String?
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var isFetching: Bool = false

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

    override init() {
        self.authorizationStatus = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func startIfNeeded() {
        livePeriod = DayPeriod.current()
        guard isEnabled else { return }
        requestLocationAndRefresh()
        scheduleRefreshTimer()
    }

    func refreshNow() {
        livePeriod = DayPeriod.current()
        guard isEnabled else { return }
        if let coord = lastCoordinate {
            Task {
                await fetchWeather(latitude: coord.latitude, longitude: coord.longitude)
            }
        } else {
            requestLocationAndRefresh()
        }
    }

    private func handleEnabledChange() {
        if isEnabled {
            startIfNeeded()
        } else {
            refreshTimer?.invalidate()
            refreshTimer = nil
            locationManager.stopUpdatingLocation()
        }
    }

    private func scheduleRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshNow()
            }
        }
    }

    private func requestLocationAndRefresh() {
        authorizationStatus = locationManager.authorizationStatus
        switch authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorized, .authorizedAlways:
            locationManager.requestLocation()
        case .denied, .restricted:
            break
        @unknown default:
            break
        }
    }

    private func fetchWeather(latitude: Double, longitude: Double) async {
        guard !isFetching else { return }
        isFetching = true
        defer { isFetching = false }

        let urlString =
            "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,weather_code&timezone=auto"
        guard let url = URL(string: urlString) else { return }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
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
            if self.isEnabled && (status == .authorized || status == .authorizedAlways) {
                manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coord = location.coordinate
        Task { @MainActor in
            self.lastCoordinate = coord
            self.updateLocationName(for: location)
            await self.fetchWeather(latitude: coord.latitude, longitude: coord.longitude)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Ignore transient CoreLocation errors
    }
}
