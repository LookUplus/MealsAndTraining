import CoreLocation
import Foundation
import Observation

@MainActor @Observable
final class ForecastStore: NSObject, CLLocationManagerDelegate {
    private(set) var city: ForecastPlace?
    private(set) var forecasts: [String: EveningForecast] = [:]
    private(set) var updatedAt: Date?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var isLocating = false
    private(set) var isUpdating = false
    private(set) var problem: String?

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let loadForecast: @Sendable (ForecastPlace, PlanDay, Calendar) async throws -> [String: EveningForecast]
    @ObservationIgnored private let location = CLLocationManager()
    @ObservationIgnored private var devicePlace: ForecastPlace?
    @ObservationIgnored private var lastLocationAttempt: Date?
    @ObservationIgnored private var fetchedZone: String?
    @ObservationIgnored private var receivedAtByDay: [String: Date] = [:]
    @ObservationIgnored private var lastForecastAttempt: Date?
    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var fetchID = UUID()

    private static let cityKey = "forecastCity.v1"
    private static let cacheKey = "selectedCityForecast.v1"

    init(defaults: UserDefaults = .standard,
         loadForecast: @escaping @Sendable (ForecastPlace, PlanDay, Calendar) async throws -> [String: EveningForecast]
            = OpenMeteo.forecast(for:starting:calendar:)) {
        self.defaults = defaults
        self.loadForecast = loadForecast
        if let data = defaults.data(forKey: Self.cityKey) {
            city = try? JSONDecoder().decode(ForecastPlace.self, from: data)
        }
        super.init()
        if let data = defaults.data(forKey: Self.cacheKey) {
            if let cache = try? JSONDecoder().decode(SavedCityForecast.self, from: data),
               cache.applies(to: city, timeZone: PlanDay.calendar.timeZone, at: Date()) {
                forecasts = cache.evenings
                receivedAtByDay = cache.receivedAtByDay ?? cache.evenings.mapValues { _ in cache.updatedAt }
                updatedAt = cache.updatedAt
                fetchedZone = cache.timeZoneID
                discardExpired(at: Date())
            } else {
                defaults.removeObject(forKey: Self.cacheKey)
            }
        }
        location.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        location.delegate = self
        authorization = location.authorizationStatus
    }

    var title: String {
        if let city { return city.displayName }
        return devicePlace == nil ? "选择预报位置" : "本机定位"
    }

    /// Only share forecasts from the latest successful request. Older fallback entries must
    /// not get a new timestamp, and no place identifier or coordinates leave the Mac.
    var latestForecasts: [String: EveningForecast] {
        guard let updatedAt else { return [:] }
        return forecasts.filter { receivedAtByDay[$0.key] == updatedAt }
    }

    var statusText: String {
        if isLocating && devicePlace == nil && city == nil { return "正在获取本机位置…" }
        if isUpdating { return "正在更新晚间预报…" }
        if let problem { return problem }
        if let updatedAt { return "最近更新 \(updatedAt.formatted(.dateTime.hour().minute()))" }
        if authorization == .denied || authorization == .restricted { return "请选择城市，或在系统设置里允许定位。" }
        return "允许定位，或选择一次城市。"
    }

    func useDeviceLocation() {
        if city != nil {
            city = nil
            defaults.removeObject(forKey: Self.cityKey)
            resetForecast()
        }
        lastLocationAttempt = nil
        problem = nil
        authorization = location.authorizationStatus
        if authorization == .notDetermined {
            if !isLocating { requestLocation(at: Date()) }
        } else {
            refresh(force: true)
        }
    }

    func selectCity(_ place: ForecastPlace) {
        if city == place {
            refresh(force: true)
            return
        }
        guard let data = try? JSONEncoder().encode(place) else { return }
        city = place
        defaults.set(data, forKey: Self.cityKey)
        devicePlace = nil
        isLocating = false
        problem = nil
        resetForecast()
        refresh(force: true)
    }

    func refresh(force: Bool = false) {
        let now = Date()
        let calendar = PlanDay.calendar
        let zone = calendar.timeZone.identifier
        if let fetchedZone, fetchedZone != zone { resetForecast() }
        discardExpired(at: now)

        authorization = location.authorizationStatus
        if city == nil {
            guard authorization == .authorizedAlways else {
                if authorization != .notDetermined { isLocating = false }
                if devicePlace != nil || !forecasts.isEmpty {
                    devicePlace = nil
                    resetForecast()
                }
                return
            }
            let locationInterval: TimeInterval = devicePlace == nil ? 10 * 60 : 3 * 60 * 60
            if !isLocating && (force || lastLocationAttempt.map({ now.timeIntervalSince($0) >= locationInterval }) != false) {
                requestLocation(at: now)
            }
        }
        guard let place = city ?? devicePlace, fetchTask == nil else { return }
        let evening = WorkoutSchedule.interval(on: PlanDay(now), calendar: calendar)
        let approachingTraining = evening.map {
            now >= $0.start.addingTimeInterval(-40 * 60) && now < $0.start
        } ?? false
        let interval: TimeInterval = approachingTraining || problem != nil ? 5 * 60 : 30 * 60
        guard force || lastForecastAttempt.map({ now < $0 || now.timeIntervalSince($0) >= interval }) != false else { return }
        lastForecastAttempt = now
        fetchedZone = zone
        isUpdating = true
        problem = nil
        let request = UUID()
        fetchID = request

        fetchTask = Task { @MainActor [weak self, loadForecast] in
            do {
                let forecast = try await loadForecast(place, PlanDay(now), calendar)
                guard let self, self.fetchID == request else { return }
                let updatedAt = Date()
                self.discardExpired(at: updatedAt)
                self.forecasts.merge(forecast) { _, fresh in fresh }
                self.receivedAtByDay.merge(forecast.mapValues { _ in updatedAt }) { _, fresh in fresh }
                self.updatedAt = updatedAt
                let tonight = PlanDay(updatedAt).key
                if forecast[tonight] == nil {
                    self.problem = self.forecasts[tonight] == nil
                        ? "今晚的预报待补全，App 会自动重试。"
                        : "新预报缺少今晚的数据，暂用之前的晚间预报。"
                }
                if self.city == place {
                    let cache = SavedCityForecast(cityID: place.id, timeZoneID: zone, updatedAt: updatedAt,
                                                  evenings: self.forecasts, receivedAtByDay: self.receivedAtByDay)
                    if let data = try? JSONEncoder().encode(cache) {
                        self.defaults.set(data, forKey: Self.cacheKey)
                    }
                }
                self.completeRequest()
                self.onChange?()
            } catch {
                guard let self, self.fetchID == request else { return }
                self.problem = self.forecasts.isEmpty
                    ? "预报暂时取不到，App 会自动重试。"
                    : "暂时连不上预报服务，正在使用最近一次预报。"
                self.completeRequest()
            }
        }
    }

    private func completeRequest() {
        fetchTask = nil
        isUpdating = false
    }

    private func discardExpired(at now: Date) {
        let today = PlanDay(now).key
        let expired = forecasts.keys.filter { key in
            guard key >= today, let received = receivedAtByDay[key] else { return true }
            return !SavedCityForecast.isFresh(received, at: now)
        }
        guard !expired.isEmpty else { return }
        for key in expired {
            forecasts.removeValue(forKey: key)
            receivedAtByDay.removeValue(forKey: key)
        }
        updatedAt = receivedAtByDay.values.max()
        if forecasts.isEmpty { defaults.removeObject(forKey: Self.cacheKey) }
        onChange?()
    }

    private func requestLocation(at time: Date) {
        lastLocationAttempt = time
        isLocating = true
        location.requestLocation()
    }

    private func resetForecast() {
        fetchID = UUID()
        fetchTask?.cancel()
        completeRequest()
        forecasts = [:]
        receivedAtByDay = [:]
        updatedAt = nil
        lastForecastAttempt = nil
        fetchedZone = nil
        defaults.removeObject(forKey: Self.cacheKey)
        onChange?()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.refresh() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last?.coordinate
        let place = coordinate.flatMap { coordinate in
            CLLocationCoordinate2DIsValid(coordinate)
                ? ForecastPlace.device(latitude: coordinate.latitude, longitude: coordinate.longitude) : nil
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isLocating = false
            guard self.city == nil else { return }
            guard let place else {
                if self.devicePlace == nil { self.problem = "暂时无法定位，可以选择一次城市。" }
                return
            }
            if self.devicePlace != place {
                self.devicePlace = place
                self.resetForecast()
            }
            self.problem = nil
            self.refresh()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isLocating = false
            if self.city == nil && self.devicePlace == nil { self.problem = "暂时无法定位，可以选择一次城市。" }
        }
    }
}
