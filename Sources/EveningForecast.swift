import Foundation

enum WorkoutSchedule {
    static let startHour = 19
    static let endHour = 20
    static let hours = "19:00–20:00"
    static let reminderTime = "18:45"
    static let reminderLead: TimeInterval = 15 * 60

    static func interval(on day: PlanDay, calendar: Calendar = PlanDay.calendar) -> DateInterval? {
        let date = DateComponents(year: day.year, month: day.month, day: day.day, hour: startHour)
        guard let start = calendar.date(from: date),
              let end = calendar.date(bySettingHour: endHour, minute: 0, second: 0, of: start) else { return nil }
        return DateInterval(start: start, end: end)
    }
}

/// Only a deliberately selected city has a persistent forecast. Device coordinates stay in memory.
struct SavedCityForecast: Codable {
    let cityID: String
    let timeZoneID: String
    let updatedAt: Date
    let evenings: [String: EveningForecast]
    var receivedAtByDay: [String: Date]? = nil

    static func isFresh(_ date: Date, at now: Date) -> Bool {
        (0..<(6 * 60 * 60)).contains(now.timeIntervalSince(date))
    }

    func applies(to place: ForecastPlace?, timeZone: TimeZone, at now: Date) -> Bool {
        place?.id == cityID && timeZone.identifier == timeZoneID && Self.isFresh(updatedAt, at: now)
    }
}

struct EveningForecast: Equatable, Codable, Sendable {
    let minimumTemperature: Double?
    let predictsRain: Bool?

    var weather: WorkoutWeather { WorkoutWeather(isRaining: predictsRain == true, temperature: minimumTemperature) }

    var summary: String {
        let rain = predictsRain.map { $0 ? "有雨" : "无雨" } ?? "降雨待更新"
        let temperature = weather.temperatureText.map { "\($0)°C" } ?? "气温待更新"
        return "\(WorkoutSchedule.hours) 预报 · \(temperature) · \(rain)"
    }
}

struct ForecastPlace: Codable, Hashable, Identifiable, Sendable {
    let name: String
    let administrativeArea: String?
    let country: String?
    let latitude: Double
    let longitude: Double

    var id: String { "\(name)/\(latitude)/\(longitude)" }

    var displayName: String {
        var parts = [name]
        for component in [administrativeArea, country].compactMap({ $0 }) where !parts.contains(component) {
            parts.append(component)
        }
        return parts.joined(separator: " · ")
    }

    static func device(latitude: Double, longitude: Double) -> Self {
        Self(name: "本机定位", administrativeArea: nil, country: nil,
             latitude: (latitude * 100).rounded() / 100, longitude: (longitude * 100).rounded() / 100)
    }
}

enum OpenMeteo {
    static let sourceURL = URL(string: "https://open-meteo.com/")!

    private enum FetchError: Error { case invalidResponse, noEveningForecast }

    static func forecast(for place: ForecastPlace, starting day: PlanDay,
                         calendar: Calendar = PlanDay.calendar) async throws -> [String: EveningForecast] {
        let url = forecastURL(for: place, timeZone: calendar.timeZone)
        let data = try await fetch(url)
        let result = try evenings(from: data, starting: day, calendar: calendar)
        guard !result.isEmpty else { throw FetchError.noEveningForecast }
        return result
    }

    static func forecastURL(for place: ForecastPlace, timeZone: TimeZone) -> URL {
        var request = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        request.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "hourly", value: "temperature_2m,rain,showers,weather_code"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "temperature_unit", value: "celsius"),
            URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "timezone", value: timeZone.identifier),
        ]
        return request.url!
    }

    static func search(_ name: String) async throws -> [ForecastPlace] {
        var request = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        request.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "language", value: "zh"),
            URLQueryItem(name: "count", value: "6"),
        ]
        let data = try await fetch(request.url!)
        let response = try JSONDecoder().decode(Locations.self, from: data)
        return (response.results ?? []).compactMap { record in
            guard (-90...90).contains(record.latitude), (-180...180).contains(record.longitude) else { return nil }
            return ForecastPlace(name: record.name, administrativeArea: record.admin1, country: record.country,
                                 latitude: record.latitude, longitude: record.longitude)
        }
    }

    static func evenings(from data: Data, starting day: PlanDay,
                         calendar: Calendar = PlanDay.calendar) throws -> [String: EveningForecast] {
        let hourly = try JSONDecoder().decode(Response.self, from: data).hourly
        var indices: [Int: Int] = [:]
        for (index, time) in hourly.time.enumerated() { indices[time] = index }
        var result: [String: EveningForecast] = [:]
        for offset in 0..<7 {
            let date = day.addingDays(offset)
            guard let interval = WorkoutSchedule.interval(on: date, calendar: calendar) else { continue }
            let start = indices[Int(interval.start.timeIntervalSince1970)]
            let end = indices[Int(interval.end.timeIntervalSince1970)]
            let temperatures = [start, end].compactMap { hourly.temperature_2m?.element(at: $0) }.filter(\.isFinite)
            let minimum = temperatures.min()
            // Accumulations at 20:00 cover the preceding hour, starting at 19:00.
            let rain = hourly.rain?.element(at: end)
            let showers = hourly.showers?.element(at: end)
            let codes = [start, end].compactMap { hourly.weather_code?.element(at: $0) }
            let wet = (rain ?? 0) > 0 || (showers ?? 0) > 0 || codes.contains(where: rainCodes.contains)
            let dry = rain == 0 && showers == 0
            let cold = minimum.map { $0 < 10 } ?? false
            // One positive observation is enough to move indoors. Outdoors needs a complete dry, mild hour.
            guard wet || cold || (dry && temperatures.count == 2) else { continue }
            result[date.key] = EveningForecast(minimumTemperature: cold || temperatures.count == 2 ? minimum : nil,
                                               predictsRain: wet ? true : (dry ? false : nil))
        }
        return result
    }

    private static let rainCodes: Set<Int> = [51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82, 95, 96, 99]

    private static func fetch(_ url: URL) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 18)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw FetchError.invalidResponse
        }
        return data
    }

    private struct Response: Decodable {
        let hourly: Hourly
    }

    private struct Hourly: Decodable {
        let time: [Int]
        let temperature_2m: [Double?]?
        let rain: [Double?]?
        let showers: [Double?]?
        let weather_code: [Int?]?
    }

    private struct Locations: Decodable {
        let results: [Result]?

        struct Result: Decodable {
            let name: String
            let admin1: String?
            let country: String?
            let latitude: Double
            let longitude: Double
        }
    }
}

private extension Array {
    func element<T>(at index: Int?) -> T? where Element == T? {
        guard let index, indices.contains(index) else { return nil }
        return self[index]
    }
}
