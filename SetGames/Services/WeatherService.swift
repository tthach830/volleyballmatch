import Foundation
import SwiftUI
import Combine
import CoreLocation

public struct CustomWeatherLocation: Codable, Hashable, Identifiable {
    public var id: String { name }
    public let name: String
    public let query: String
    public let lat: Double
    public let lon: Double
    
    public init(name: String, query: String, lat: Double, lon: Double) {
        self.name = name
        self.query = query
        self.lat = lat
        self.lon = lon
    }
}

// MARK: - Daily Volleyball Weather & Criteria
public enum VolleyballSuitability: String, Codable {
    case good
    case fair
    case poor
    
    public var dotColor: Color {
        switch self {
        case .good: return .green
        case .fair: return .yellow
        case .poor: return .red
        }
    }
    
    public var title: String {
        switch self {
        case .good: return "Good"
        case .fair: return "Fair"
        case .poor: return "Poor"
        }
    }
}

public struct VolleyballCriteria: Codable, Equatable {
    public var minTemp: Int = 60
    public var maxTemp: Int = 80
    public var maxWind: Int = 10
    public var maxUV: Double = 4.0
    
    public static let `default` = VolleyballCriteria(minTemp: 60, maxTemp: 80, maxWind: 10, maxUV: 4.0)
    
    public static func from(preset: SmartForecastPreset) -> VolleyballCriteria {
        preset.defaultCriteria
    }
}

public enum SmartForecastPreset: String, CaseIterable, Identifiable {
    case primeDoubles = "Prime Doubles"
    case casualBeach = "Casual Beach"
    case windyTolerant = "Windy / Any Game"
    
    public var id: String { rawValue }
    
    public var icon: String {
        switch self {
        case .primeDoubles: return "🏐"
        case .casualBeach: return "🏖️"
        case .windyTolerant: return "🌪️"
        }
    }
    
    public var label: String {
        "BEACH VOLLEYBALL"
    }
    
    public var subtitle: String {
        switch self {
        case .primeDoubles: return "Optimal"
        case .casualBeach: return "Casual Play"
        case .windyTolerant: return "Wind Tolerant"
        }
    }
    
    public var defaultCriteria: VolleyballCriteria {
        switch self {
        case .primeDoubles:
            return VolleyballCriteria(minTemp: 65, maxTemp: 82, maxWind: 10, maxUV: 6.0)
        case .casualBeach:
            return VolleyballCriteria(minTemp: 60, maxTemp: 86, maxWind: 14, maxUV: 8.0)
        case .windyTolerant:
            return VolleyballCriteria(minTemp: 58, maxTemp: 88, maxWind: 18, maxUV: 9.0)
        }
    }
}

extension VolleyballCriteria {
    public func evaluate(day: DailyVolleyballWeather) -> (suitability: VolleyballSuitability, reason: String, tip: String) {
        var issues: [String] = []
        var warnings: [String] = []
        
        // Wind speed check
        if day.windMax > maxWind + 3 {
            issues.append("Too windy (\(day.windMax) mph)")
        } else if day.windMax > maxWind {
            warnings.append("Breezy (\(day.windMax) mph)")
        }
        
        // Temperature check
        if day.tempMax > maxTemp {
            issues.append("Too hot (\(day.tempMax)°F)")
        } else if day.tempAvg < minTemp - 6 {
            issues.append("Too cold (\(day.tempAvg)°F)")
        } else if day.tempAvg < minTemp {
            warnings.append("Chilly (\(day.tempAvg)°F)")
        }
        
        // UV Index check
        if day.uvMax > maxUV + 2.5 {
            warnings.append("High UV (\(String(format: "%.1f", day.uvMax)))")
        } else if day.uvMax > maxUV {
            warnings.append("Elevated UV (\(String(format: "%.1f", day.uvMax)))")
        }
        
        let textLower = day.conditionText.lowercased()
        if textLower.contains("rain") || textLower.contains("storm") || textLower.contains("drizzle") {
            issues.append("Rain: \(day.conditionText)")
        }
        
        if !issues.isEmpty {
            let reason = issues.joined(separator: " • ")
            let tip: String
            if issues.contains(where: { $0.lowercased().contains("wind") }) {
                tip = "High coastal wind: Keep sets low and passes tight to the net."
            } else if issues.contains(where: { $0.lowercased().contains("hot") }) {
                tip = "Hot sand alert: Sand socks and heavy hydration required."
            } else if issues.contains(where: { $0.lowercased().contains("rain") }) {
                tip = "Wet sand & slick balls: Indoor play recommended."
            } else {
                tip = "Chilly morning: Layer up with windbreaker & thermal gear."
            }
            return (.poor, reason, tip)
        } else if !warnings.isEmpty {
            let reason = warnings.joined(separator: " • ")
            let tip = warnings.contains(where: { $0.lowercased().contains("breezy") })
                ? "Moderate ocean breeze: Slight ball drift on deep float serves."
                : "Moderate sun exposure: SPF 30+ sunscreen & sunglasses recommended."
            return (.fair, reason, tip)
        } else {
            return (.good, "Good for Volleyball", "Prime beach conditions: Low wind drift, comfortable temp, crisp sets.")
        }
    }
    
    public func evaluate(hour: HourlyVolleyballWeather) -> (suitability: VolleyballSuitability, label: String, tip: String) {
        var issues: [String] = []
        var warnings: [String] = []
        
        // Wind speed check
        if hour.windMph > maxWind + 3 {
            issues.append("Too windy (\(hour.windMph) mph)")
        } else if hour.windMph > maxWind {
            warnings.append("Breezy (\(hour.windMph) mph)")
        }
        
        // Temperature check
        if hour.temp > maxTemp {
            issues.append("Too hot (\(hour.temp)°F)")
        } else if hour.temp < minTemp - 4 {
            issues.append("Too cold (\(hour.temp)°F)")
        } else if hour.temp < minTemp {
            warnings.append("Chilly (\(hour.temp)°F)")
        } else if hour.temp > maxTemp - 2 {
            warnings.append("Warm (\(hour.temp)°F)")
        }
        
        // UV index check
        if hour.uvIndex > maxUV + 2.5 {
            issues.append("High UV (\(String(format: "%.1f", hour.uvIndex)))")
        } else if hour.uvIndex > maxUV {
            warnings.append("Moderate UV (\(String(format: "%.1f", hour.uvIndex)))")
        }
        
        let textLower = hour.conditionText.lowercased()
        if textLower.contains("rain") || textLower.contains("storm") {
            issues.append("Rain")
        }
        
        if !issues.isEmpty {
            return (.poor, issues.first ?? "Poor", issues.joined(separator: " • "))
        } else if !warnings.isEmpty {
            return (.fair, warnings.first ?? "Fair", warnings.joined(separator: " • "))
        } else {
            return (.good, "Good to Play", "Prime conditions: Low wind drift, comfortable temp, crisp sets.")
        }
    }
    
    public func evaluate(current: CurrentVolleyballWeather) -> (suitability: VolleyballSuitability, label: String, tip: String) {
        var issues: [String] = []
        var warnings: [String] = []
        
        if current.windMph > maxWind + 3 {
            issues.append("Too windy (\(current.windMph) mph)")
        } else if current.windMph > maxWind {
            warnings.append("Breezy (\(current.windMph) mph)")
        }
        
        if current.tempF > maxTemp {
            issues.append("Too hot (\(current.tempF)°F)")
        } else if current.tempF < minTemp - 4 {
            issues.append("Too cold (\(current.tempF)°F)")
        } else if current.tempF < minTemp {
            warnings.append("Chilly (\(current.tempF)°F)")
        } else if current.tempF > maxTemp - 2 {
            warnings.append("Warm (\(current.tempF)°F)")
        }
        
        if current.uvIndex > maxUV + 2.5 {
            issues.append("High UV (\(String(format: "%.1f", current.uvIndex)))")
        } else if current.uvIndex > maxUV {
            warnings.append("Moderate UV (\(String(format: "%.1f", current.uvIndex)))")
        }
        
        let textLower = current.conditionText.lowercased()
        if textLower.contains("rain") || textLower.contains("storm") {
            issues.append("Rain")
        }
        
        if !issues.isEmpty {
            return (.poor, "Poor Now", issues.joined(separator: " • "))
        } else if !warnings.isEmpty {
            return (.fair, "Fair Now", warnings.joined(separator: " • "))
        } else {
            return (.good, "Great Now", "Prime conditions right now: Low wind drift, comfortable temp, crisp sets.")
        }
    }
    
    public func calculateBestPlayingWindowDetails(daylightHours: [HourlyVolleyballWeather]) -> BestPlayingWindowInfo {
        guard !daylightHours.isEmpty else {
            return BestPlayingWindowInfo(windowText: "No Data", suitability: .poor, summaryText: "Unavailable", score: 0)
        }
        
        let evaluated = daylightHours.map { (hour: $0, eval: evaluate(hour: $0)) }
        
        // Helper to find the longest contiguous block matching a condition
        func findLongestStreak(predicate: (VolleyballSuitability) -> Bool) -> (start: Int, length: Int) {
            var bestStart = -1
            var bestLen = 0
            var curStart = -1
            var curLen = 0
            
            for (i, item) in evaluated.enumerated() {
                if predicate(item.eval.suitability) {
                    if curStart == -1 { curStart = i }
                    curLen += 1
                    if curLen > bestLen {
                        bestLen = curLen
                        bestStart = curStart
                    }
                } else {
                    curStart = -1
                    curLen = 0
                }
            }
            return (bestStart, bestLen)
        }
        
        // 1. Contiguous block of "good" hours (at least 2 hours)
        let (goodStart, goodLen) = findLongestStreak { $0 == .good }
        if goodLen >= 2 && goodStart >= 0 && goodStart + goodLen <= evaluated.count {
            let slice = Array(evaluated[goodStart..<(goodStart + goodLen)].map { $0.hour })
            if let startH = slice.first, let endH = slice.last {
                let avgTemp = slice.reduce(0) { $0 + $1.temp } / max(1, slice.count)
                let maxWind = slice.map { $0.windMph }.max() ?? 8
                let maxUv = slice.map { $0.uvIndex }.max() ?? 3.0
                let score = goodLen * 10 + (25 - maxWind)
                return BestPlayingWindowInfo(
                    windowText: "\(startH.hourLabel) – \(endH.hourLabel)",
                    suitability: .good,
                    summaryText: "\(avgTemp)°F • 💨 \(maxWind) mph • ☀️ UV \(String(format: "%.1f", maxUv))",
                    score: score
                )
            }
        }
        
        // 2. Contiguous block of playable ("good" or "fair") hours (at least 1 hour)
        let (fairStart, fairLen) = findLongestStreak { $0 != .poor }
        if fairLen >= 1 && fairStart >= 0 && fairStart + fairLen <= evaluated.count {
            let slice = Array(evaluated[fairStart..<(fairStart + fairLen)].map { $0.hour })
            if let startH = slice.first, let endH = slice.last {
                let avgTemp = slice.reduce(0) { $0 + $1.temp } / max(1, slice.count)
                let maxWind = slice.map { $0.windMph }.max() ?? 10
                return BestPlayingWindowInfo(
                    windowText: "\(startH.hourLabel) – \(endH.hourLabel)",
                    suitability: .fair,
                    summaryText: "\(avgTemp)°F • 💨 \(maxWind) mph (Breeze)",
                    score: fairLen * 5
                )
            }
        }
        
        return BestPlayingWindowInfo(
            windowText: "Poor All Day",
            suitability: .poor,
            summaryText: "Challenging wind, heat, or rain",
            score: 0
        )
    }
    
    public func calculateBestPlayingWindow(daylightHours: [HourlyVolleyballWeather]) -> (windowText: String, isGreen: Bool)? {
        let details = calculateBestPlayingWindowDetails(daylightHours: daylightHours)
        if details.suitability == .poor { return nil }
        return (details.windowText, details.suitability == .good)
    }
}

public struct BestPlayingWindowInfo: Equatable {
    public let windowText: String
    public let suitability: VolleyballSuitability
    public let summaryText: String
    public let score: Int
    
    public init(windowText: String, suitability: VolleyballSuitability, summaryText: String, score: Int = 0) {
        self.windowText = windowText
        self.suitability = suitability
        self.summaryText = summaryText
        self.score = score
    }
}

public struct HourlyVolleyballWeather: Identifiable, Codable, Hashable {
    public var id: String { timeStr }
    public let timeStr: String
    public let hourLabel: String
    public let hour24: Int
    public let temp: Int
    public let windMph: Int
    public let uvIndex: Double
    public let precipProb: Int
    public let precipInch: Double
    public let waterTempF: Int?
    public let conditionEmoji: String
    public let conditionText: String
    
    public init(
        timeStr: String,
        hourLabel: String,
        hour24: Int,
        temp: Int,
        windMph: Int,
        uvIndex: Double,
        precipProb: Int = 0,
        precipInch: Double = 0.0,
        waterTempF: Int? = nil,
        conditionEmoji: String,
        conditionText: String
    ) {
        self.timeStr = timeStr
        self.hourLabel = hourLabel
        self.hour24 = hour24
        self.temp = temp
        self.windMph = windMph
        self.uvIndex = uvIndex
        self.precipProb = precipProb
        self.precipInch = precipInch
        self.waterTempF = waterTempF
        self.conditionEmoji = conditionEmoji
        self.conditionText = conditionText
    }
}

public struct CurrentVolleyballWeather: Codable, Hashable {
    public let courtLocation: String
    public let tempF: Int
    public let feelsLikeF: Int
    public let windMph: Int
    public let windGustsMph: Int
    public let windDirectionLabel: String
    public let humidityPct: Int
    public let uvIndex: Double
    public let precipProb: Int
    public let precipInch: Double
    public let waterTempF: Int?
    public let conditionEmoji: String
    public let conditionText: String
    public let highTempF: Int
    public let lowTempF: Int
    public let observedAtLabel: String
    public let isDay: Bool
    
    public init(
        courtLocation: String,
        tempF: Int,
        feelsLikeF: Int,
        windMph: Int,
        windGustsMph: Int,
        windDirectionLabel: String,
        humidityPct: Int,
        uvIndex: Double,
        precipProb: Int,
        precipInch: Double,
        waterTempF: Int? = nil,
        conditionEmoji: String,
        conditionText: String,
        highTempF: Int,
        lowTempF: Int,
        observedAtLabel: String,
        isDay: Bool = true
    ) {
        self.courtLocation = courtLocation
        self.tempF = tempF
        self.feelsLikeF = feelsLikeF
        self.windMph = windMph
        self.windGustsMph = windGustsMph
        self.windDirectionLabel = windDirectionLabel
        self.humidityPct = humidityPct
        self.uvIndex = uvIndex
        self.precipProb = precipProb
        self.precipInch = precipInch
        self.waterTempF = waterTempF
        self.conditionEmoji = conditionEmoji
        self.conditionText = conditionText
        self.highTempF = highTempF
        self.lowTempF = lowTempF
        self.observedAtLabel = observedAtLabel
        self.isDay = isDay
    }
}

public struct DailyVolleyballWeather: Identifiable, Codable, Hashable {
    public var id: String { "\(courtLocation)_\(dateStr)" }
    public let courtLocation: String
    public let dateIndex: Int
    public let dateStr: String
    public let dayName: String
    public let dateFormatted: String
    public let fullDayTitle: String
    public let tempMax: Int
    public let tempMin: Int
    public let tempAvg: Int
    public let windMax: Int
    public let uvMax: Double
    public let conditionEmoji: String
    public let conditionText: String
    public let sunrise: String
    public let sunset: String
    public let daylightHours: [HourlyVolleyballWeather]
    
    public init(
        courtLocation: String,
        dateIndex: Int,
        dateStr: String,
        dayName: String,
        dateFormatted: String,
        fullDayTitle: String,
        tempMax: Int,
        tempMin: Int,
        tempAvg: Int,
        windMax: Int,
        uvMax: Double,
        conditionEmoji: String,
        conditionText: String,
        sunrise: String = "6:56 AM",
        sunset: String = "7:04 PM",
        daylightHours: [HourlyVolleyballWeather] = []
    ) {
        self.courtLocation = courtLocation
        self.dateIndex = dateIndex
        self.dateStr = dateStr
        self.dayName = dayName
        self.dateFormatted = dateFormatted
        self.fullDayTitle = fullDayTitle
        self.tempMax = tempMax
        self.tempMin = tempMin
        self.tempAvg = tempAvg
        self.windMax = windMax
        self.uvMax = uvMax
        self.conditionEmoji = conditionEmoji
        self.conditionText = conditionText
        self.sunrise = sunrise
        self.sunset = sunset
        self.daylightHours = daylightHours
    }
}

public struct BeachWeatherForecast: Identifiable, Codable, Hashable {
    public var id: String { "\(courtLocation)_\(dateSlot)" }
    public let courtLocation: String
    public let dateSlot: String
    public let tempF: Int
    public let uvIndex: Double
    public let windMph: Int
    public let conditionEmoji: String
    public let conditionText: String
    
    public init(
        courtLocation: String,
        dateSlot: String,
        tempF: Int,
        uvIndex: Double,
        windMph: Int,
        conditionEmoji: String,
        conditionText: String
    ) {
        self.courtLocation = courtLocation
        self.dateSlot = dateSlot
        self.tempF = tempF
        self.uvIndex = uvIndex
        self.windMph = windMph
        self.conditionEmoji = conditionEmoji
        self.conditionText = conditionText
    }
    
    public var uvCategory: String {
        switch uvIndex {
        case ..<3.0: return "Low"
        case ..<6.0: return "Moderate"
        case ..<8.0: return "High"
        case ..<11.0: return "Very High"
        default: return "Extreme"
        }
    }
    
    public var uvColor: Color {
        switch uvIndex {
        case ..<3.0: return .green
        case ..<6.0: return Color(red: 0.95, green: 0.7, blue: 0.1) // Amber/Yellow
        case ..<8.0: return .orange
        case ..<11.0: return .red
        default: return .purple
        }
    }
    
    public var uvSunscreenAdvice: String {
        switch uvIndex {
        case ..<3.0: return "Minimal sun protection needed."
        case ..<6.0: return "Apply SPF 30+ sunscreen and wear sunglasses."
        case ..<8.0: return "Generous SPF 50+, hat & sunglasses strongly recommended."
        default: return "Extreme exposure: seek shade between sets and reapply SPF often."
        }
    }
    
    public var windDirection: String {
        "NW"
    }
    
    public var windCategory: String {
        switch windMph {
        case ..<6: return "Calm"
        case ..<12: return "Breezy"
        case ..<18: return "Windy"
        default: return "High Wind"
        }
    }
    
    public var windAdvice: String {
        switch windMph {
        case ..<6:
            return "Ideal beach conditions • Crisp sets and consistent float serves."
        case ..<12:
            return "Gentle ocean breeze • Mild ball drift; favor tighter setting."
        case ..<18:
            return "Noticeable wind • Ball floats quickly; adjust approach and deep passes."
        default:
            return "High coastal gusts • Tough passing; keep sets low and aggressive."
        }
    }
    
    public var compactSummary: String {
        "\(tempF)°F • UV \(Int(uvIndex.rounded())) (\(uvCategory)) • 💨 \(windMph) mph (\(windCategory))"
    }
}

@MainActor
public class WeatherService: ObservableObject {
    public static let shared = WeatherService()
    private static let customLocationsKey = "vb_custom_weather_locations"
    
    @Published public private(set) var cache: [String: BeachWeatherForecast] = [:]
    @Published public private(set) var weeklyCache: [String: [DailyVolleyballWeather]] = [:]
    @Published public private(set) var currentCache: [String: CurrentVolleyballWeather] = [:]
    @Published public private(set) var customLocations: [CustomWeatherLocation] = []
    private var inFlightTasks: [String: Task<BeachWeatherForecast?, Never>] = [:]
    
    private init() {
        loadCustomLocations()
    }
    
    public func loadCustomLocations() {
        if let data = UserDefaults.standard.data(forKey: Self.customLocationsKey),
           let decoded = try? JSONDecoder().decode([CustomWeatherLocation].self, from: data) {
            customLocations = decoded
        }
    }
    
    private func saveCustomLocations() {
        if let data = try? JSONEncoder().encode(customLocations) {
            UserDefaults.standard.set(data, forKey: Self.customLocationsKey)
        }
    }
    
    public func addCustomLocation(_ loc: CustomWeatherLocation) {
        customLocations.removeAll { $0.name.caseInsensitiveCompare(loc.name) == .orderedSame }
        customLocations.append(loc)
        saveCustomLocations()
    }
    
    public func removeCustomLocation(named name: String) {
        customLocations.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        saveCustomLocations()
    }
    
    public static func parseLatLon(_ text: String) -> (lat: Double, lon: Double)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts: [String]
        if trimmed.contains(",") {
            parts = trimmed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        } else {
            parts = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        }
        guard parts.count == 2,
              let lat = Double(parts[0]),
              let lon = Double(parts[1]),
              lat >= -90, lat <= 90,
              lon >= -180, lon <= 180 else {
            return nil
        }
        return (lat, lon)
    }
    
    public func resolveAndAddLocation(query: String, customLabel: String?) async throws -> CustomWeatherLocation {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let labelClean = (customLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            throw NSError(domain: "WeatherService", code: 400, userInfo: [NSLocalizedDescriptionKey: "Please enter an address, ZIP code, or lat,long."])
        }
        
        // 1. Direct "lat, long" coordinates
        if let coords = Self.parseLatLon(q) {
            var resolvedName = labelClean
            if resolvedName.isEmpty {
                let geocoder = CLGeocoder()
                if let placemarks = try? await geocoder.reverseGeocodeLocation(CLLocation(latitude: coords.lat, longitude: coords.lon)),
                   let top = placemarks.first {
                    let place = top.subLocality ?? top.locality ?? top.name
                    let state = top.administrativeArea ?? ""
                    if let place = place, !place.isEmpty {
                        resolvedName = state.isEmpty ? place : "\(place), \(state)"
                    }
                }
            }
            if resolvedName.isEmpty {
                resolvedName = String(format: "Coords (%.4f, %.4f)", coords.lat, coords.lon)
            }
            let loc = CustomWeatherLocation(name: resolvedName, query: q, lat: coords.lat, lon: coords.lon)
            addCustomLocation(loc)
            return loc
        }
        
        // 2. 5-digit US ZIP code via Zippopotam.us first
        let zipDigits = q.split(separator: "-").first.map(String.init) ?? q
        if zipDigits.count == 5, zipDigits.allSatisfy({ $0.isNumber }) {
            if let url = URL(string: "https://api.zippopotam.us/us/\(zipDigits)"),
               let (data, res) = try? await URLSession.shared.data(from: url),
               let http = res as? HTTPURLResponse, http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let places = json["places"] as? [[String: Any]],
               let first = places.first,
               let latStr = first["latitude"] as? String,
               let lonStr = first["longitude"] as? String,
               let lat = Double(latStr),
               let lon = Double(lonStr) {
                let city = (first["place name"] as? String) ?? zipDigits
                let state = (first["state abbreviation"] as? String) ?? ""
                let defaultName = state.isEmpty ? "\(city) (\(zipDigits))" : "\(city), \(state) (\(zipDigits))"
                let loc = CustomWeatherLocation(name: labelClean.isEmpty ? defaultName : labelClean, query: q, lat: lat, lon: lon)
                addCustomLocation(loc)
                return loc
            }
        }
        
        // 3. Apple CLGeocoder (handles street addresses, cities, landmarks, and ZIP codes)
        let geocoder = CLGeocoder()
        if let placemarks = try? await geocoder.geocodeAddressString(q),
           let top = placemarks.first,
           let clLoc = top.location {
            let place = top.name ?? top.locality ?? top.subLocality ?? q
            let city = top.locality ?? ""
            let state = top.administrativeArea ?? ""
            var defaultName = place
            if !city.isEmpty && !defaultName.lowercased().contains(city.lowercased()) {
                defaultName += ", \(city)"
            } else if !state.isEmpty && !defaultName.lowercased().contains(state.lowercased()) {
                defaultName += ", \(state)"
            }
            let loc = CustomWeatherLocation(
                name: labelClean.isEmpty ? defaultName : labelClean,
                query: q,
                lat: clLoc.coordinate.latitude,
                lon: clLoc.coordinate.longitude
            )
            addCustomLocation(loc)
            return loc
        }
        
        // 4. Fallback: Open-Meteo Geocoding API
        if let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=1&language=en&format=json"),
           let (data, res) = try? await URLSession.shared.data(from: url),
           let http = res as? HTTPURLResponse, http.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let results = json["results"] as? [[String: Any]],
           let first = results.first,
           let lat = first["latitude"] as? Double,
           let lon = first["longitude"] as? Double {
            let place = (first["name"] as? String) ?? q
            let state = (first["admin1"] as? String) ?? ""
            let defaultName = state.isEmpty ? place : "\(place), \(state)"
            let loc = CustomWeatherLocation(name: labelClean.isEmpty ? defaultName : labelClean, query: q, lat: lat, lon: lon)
            addCustomLocation(loc)
            return loc
        }
        
        throw NSError(
            domain: "WeatherService",
            code: 404,
            userInfo: [NSLocalizedDescriptionKey: "Could not find coordinates for \"\(q)\". Try a street address, 5-digit ZIP code, or lat,long (e.g. 36.9631, -122.0016)."]
        )
    }
    
    private let gpsHelper = GPSOneShotHelper()
    
    public func resolveAndAddCurrentGPSLocation() async throws -> CustomWeatherLocation {
        let coord = try await gpsHelper.requestCurrentCoordinate()
        let lat = coord.latitude
        let lon = coord.longitude
        var placeLabel = ""
        let geocoder = CLGeocoder()
        if let placemarks = try? await geocoder.reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon)),
           let top = placemarks.first {
            let place = top.subLocality ?? top.locality ?? top.name ?? ""
            let state = top.administrativeArea ?? ""
            if !place.isEmpty {
                placeLabel = state.isEmpty ? place : "\(place), \(state)"
            }
        }
        let name = placeLabel.isEmpty
            ? String(format: "Current Location (%.3f, %.3f)", lat, lon)
            : "Current Location • \(placeLabel)"
        let loc = CustomWeatherLocation(
            name: name,
            query: String(format: "%.5f, %.5f", lat, lon),
            lat: lat,
            lon: lon
        )
        addCustomLocation(loc)
        return loc
    }
    
    // Coordinates for known courts/beaches + custom saved locations
    public static func coordinates(for court: String) -> (lat: Double, lon: Double) {
        let trimmed = court.trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = trimmed.lowercased()
        
        if let data = UserDefaults.standard.data(forKey: customLocationsKey),
           let customList = try? JSONDecoder().decode([CustomWeatherLocation].self, from: data),
           let matched = customList.first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == clean }) {
            return (matched.lat, matched.lon)
        }
        
        if let direct = parseLatLon(trimmed) {
            return direct
        }
        
        if clean.contains("dream") {
            return (36.9619, -122.0248) // Dream Inn / Cowell Beach, Santa Cruz
        } else if clean.contains("harbor") {
            return (36.9631, -122.0016) // Santa Cruz Harbor Beach
        } else if clean.contains("capitola") {
            return (36.9722, -121.9525) // Capitola Beach
        } else if clean.contains("4th") || clean.contains("seabright") {
            return (36.9650, -122.0100) // 4th Ave / Seabright Beach
        } else if clean.contains("manhattan") {
            return (33.8837, -118.4116) // Manhattan Beach Pier
        } else if clean.contains("hermosa") {
            return (33.8617, -118.4011) // Hermosa Beach
        } else if clean.contains("huntington") {
            return (33.6595, -117.9988) // Huntington Beach
        } else {
            // Default: Main Beach, Santa Cruz
            return (36.9638, -122.0179)
        }
    }
    
    private func cacheKey(court: String, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HH"
        formatter.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        let dateKey = formatter.string(from: date)
        let cleanCourt = court.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(cleanCourt)_\(dateKey)"
    }
    
    public func cachedForecast(for court: String, on date: Date) -> BeachWeatherForecast? {
        let key = cacheKey(court: court, date: date)
        return cache[key]
    }
    
    @discardableResult
    public func loadForecast(for court: String, on date: Date) -> BeachWeatherForecast? {
        let key = cacheKey(court: court, date: date)
        if let existing = cache[key] {
            return existing
        }
        
        // If already fetching, return nil for now until published
        if inFlightTasks[key] != nil {
            return nil
        }
        
        let task = Task { [weak self] () -> BeachWeatherForecast? in
            guard let self = self else { return nil }
            let forecast = await self.fetchForecast(for: court, on: date)
            await MainActor.run {
                if let forecast = forecast {
                    self.cache[key] = forecast
                }
                self.inFlightTasks.removeValue(forKey: key)
            }
            return forecast
        }
        inFlightTasks[key] = task
        return nil
    }
    
    public func fetchForecast(for court: String, on date: Date) async -> BeachWeatherForecast? {
        let coords = Self.coordinates(for: court)
        let baseParams = "latitude=\(coords.lat)&longitude=\(coords.lon)&hourly=temperature_2m,uv_index,wind_speed_10m,wind_gusts_10m,weather_code&temperature_unit=fahrenheit&wind_speed_unit=mph&timezone=auto&past_days=7&forecast_days=14"
        // Use NOAA National Blend of Models (NBM) — more accurate for US coastal locations
        let nbmURLString = "https://api.open-meteo.com/v1/forecast?\(baseParams)&models=ncep_nbm_conus"
        let defaultURLString = "https://api.open-meteo.com/v1/forecast?\(baseParams)"
        
        for urlString in [nbmURLString, defaultURLString] {
            guard let url = URL(string: urlString) else { continue }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { continue }
                let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
                return parseClosestHour(from: decoded, court: court, targetDate: date)
            } catch {
                continue
            }
        }
        return fallbackForecast(for: court, on: date)
    }
    
    public static let coastalWaterSensors: [(name: String, lat: Double, lon: Double)] = [
        ("Main Beach Wharf", 36.9638, -122.0179),
        ("Dream Inn / Cowell", 36.9619, -122.0248),
        ("Harbor Beach", 36.9631, -122.0016),
        ("Seabright / 4th Ave", 36.9650, -122.0100),
        ("Twin Lakes Beach", 36.9620, -121.9960),
        ("Pleasure Point", 36.9585, -121.9715),
        ("Capitola Wharf", 36.9722, -121.9525),
        ("Rio Del Mar / Seacliff", 36.9690, -121.9080),
        ("Natural Bridges", 36.9503, -122.0573),
        ("Monterey Beach", 36.6020, -121.8880),
        ("Half Moon Bay", 37.4950, -122.4630),
        ("Pacifica Beach", 37.5985, -122.5025),
        ("SF Ocean Beach", 37.7594, -122.5107),
        ("Santa Barbara East Beach", 34.4133, -119.6710),
        ("Santa Monica / Venice", 34.0092, -118.4973),
        ("Manhattan Beach Pier", 33.8837, -118.4116),
        ("Hermosa Beach Pier", 33.8617, -118.4011),
        ("Redondo Beach", 33.8358, -118.3910),
        ("Huntington Beach Pier", 33.6595, -117.9988),
        ("Newport / Balboa Pier", 33.6050, -117.9290),
        ("Laguna Beach", 33.5422, -117.7854),
        ("San Clemente Pier", 33.4197, -117.6225),
        ("Oceanside / Carlsbad", 33.1959, -117.3795),
        ("Mission / Pacific Beach", 32.7702, -117.2530)
    ]
    
    public static func distanceInMiles(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let loc1 = CLLocation(latitude: lat1, longitude: lon1)
        let loc2 = CLLocation(latitude: lat2, longitude: lon2)
        return loc1.distance(from: loc2) / 1609.344
    }
    
    fileprivate static func isNearBeachOrWaterSensor(coords: (lat: Double, lon: Double), marineResponse: OpenMeteoMarineResponse?) -> Bool {
        for sensor in coastalWaterSensors {
            if distanceInMiles(lat1: coords.lat, lon1: coords.lon, lat2: sensor.lat, lon2: sensor.lon) <= 2.0 {
                return true
            }
        }
        if let marine = marineResponse,
           let mLat = marine.latitude,
           let mLon = marine.longitude,
           (marine.elevation ?? 0.0) <= 2.0 {
            if distanceInMiles(lat1: coords.lat, lon1: coords.lon, lat2: mLat, lon2: mLon) <= 2.0 {
                return true
            }
        }
        return false
    }
    
    public func fetchWeeklyForecast(for court: String) async -> [DailyVolleyballWeather] {
        return await fetchWeatherBundle(for: court, forceRefresh: false).days
    }
    
    public func fetchWeatherBundle(for court: String, forceRefresh: Bool = false) async -> (current: CurrentVolleyballWeather, days: [DailyVolleyballWeather]) {
        let cleanCourt = court.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !forceRefresh,
           let cachedDays = weeklyCache[cleanCourt],
           let cachedCurrent = currentCache[cleanCourt] {
            return (cachedCurrent, cachedDays)
        }
        
        let coords = Self.coordinates(for: court)
        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(coords.lat)&longitude=\(coords.lon)&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,wind_gusts_10m,wind_direction_10m,precipitation,is_day&daily=weather_code,temperature_2m_max,temperature_2m_min,uv_index_max,wind_speed_10m_max,sunrise,sunset&hourly=temperature_2m,uv_index,wind_speed_10m,weather_code,precipitation_probability,precipitation&temperature_unit=fahrenheit&wind_speed_unit=mph&precipitation_unit=inch&timezone=auto&forecast_days=7"
        let marineURLString = "https://marine-api.open-meteo.com/v1/marine?latitude=\(coords.lat)&longitude=\(coords.lon)&hourly=sea_surface_temperature&temperature_unit=fahrenheit&timezone=auto&forecast_days=7"
        
        guard let url = URL(string: urlString) else {
            let fallbackDays = fallbackWeeklyForecast(for: court)
            let fallbackCurrent = fallbackCurrentWeather(for: court, days: fallbackDays)
            return (fallbackCurrent, fallbackDays)
        }
        
        var marineDecoded: OpenMeteoMarineResponse? = nil
        if let marineURL = URL(string: marineURLString),
           let (mData, mRes) = try? await URLSession.shared.data(from: marineURL),
           let mHttp = mRes as? HTTPURLResponse, mHttp.statusCode == 200 {
            marineDecoded = try? JSONDecoder().decode(OpenMeteoMarineResponse.self, from: mData)
        }
        
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                let fallbackDays = fallbackWeeklyForecast(for: court)
                let fallbackCurrent = fallbackCurrentWeather(for: court, days: fallbackDays)
                return (fallbackCurrent, fallbackDays)
            }
            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            let days = parseWeeklyForecast(from: decoded, court: court, coords: coords, marineResponse: marineDecoded)
            let current = parseCurrentWeather(from: decoded, days: days, court: court, coords: coords, marineResponse: marineDecoded)
            weeklyCache[cleanCourt] = days
            currentCache[cleanCourt] = current
            return (current, days)
        } catch {
            let fallbackDays = fallbackWeeklyForecast(for: court)
            let fallbackCurrent = fallbackCurrentWeather(for: court, days: fallbackDays)
            return (fallbackCurrent, fallbackDays)
        }
    }
    
    private static func windDirectionCompass(degrees: Double?) -> String {
        guard let degrees = degrees else { return "NW" }
        let directions = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let normalized = (degrees.truncatingRemainder(dividingBy: 360.0) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let idx = Int((normalized / 45.0).rounded()) % 8
        return directions[idx]
    }
    
    private func parseCurrentWeather(
        from response: OpenMeteoResponse,
        days: [DailyVolleyballWeather],
        court: String,
        coords: (lat: Double, lon: Double),
        marineResponse: OpenMeteoMarineResponse?
    ) -> CurrentVolleyballWeather {
        guard let cur = response.current else {
            return fallbackCurrentWeather(for: court, days: days)
        }
        
        let showWaterTemp = Self.isNearBeachOrWaterSensor(coords: coords, marineResponse: marineResponse)
        var marineTempMap: [String: Int] = [:]
        if let mHourly = marineResponse?.hourly,
           let mTimes = mHourly.time,
           let mTemps = mHourly.sea_surface_temperature {
            for (idx, tStr) in mTimes.enumerated() where idx < mTemps.count {
                if let sst = mTemps[idx] {
                    marineTempMap[tStr] = Int(sst.rounded())
                }
            }
        }
        let defaultCoastalWaterTemp = coords.lat <= 35.0 ? 64 : 59
        
        let targetHourKey: String = {
            if let t = cur.time, t.count >= 13 {
                return "\(t.prefix(13)):00"
            }
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd'T'HH:00"
            fmt.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
            return fmt.string(from: Date())
        }()
        
        var matchedUV: Double = 0.0
        var matchedPrecipProb: Int = 0
        if let h = response.hourly {
            if let idx = h.time.firstIndex(of: targetHourKey) {
                if idx < h.uv_index.count {
                    matchedUV = h.uv_index[idx]
                }
                if let probs = h.precipitation_probability, idx < probs.count, let p = probs[idx] {
                    matchedPrecipProb = p
                }
            }
        }
        
        let code = cur.weather_code ?? 0
        let (emoji, text) = weatherCodeInterpretation(code)
        let isDay = (cur.is_day ?? 1) != 0
        let tempF = Int((cur.temperature_2m ?? Double(days.first?.tempAvg ?? 68)).rounded())
        let feelsLikeF = Int((cur.apparent_temperature ?? Double(tempF)).rounded())
        let windMph = Int((cur.wind_speed_10m ?? 7.0).rounded())
        let windGustsMph = Int((cur.wind_gusts_10m ?? Double(windMph)).rounded())
        let windDir = Self.windDirectionCompass(degrees: cur.wind_direction_10m)
        let humidityPct = Int((cur.relative_humidity_2m ?? 60.0).rounded())
        let precipInch = cur.precipitation ?? 0.0
        let waterTempF: Int? = showWaterTemp ? (marineTempMap[targetHourKey] ?? defaultCoastalWaterTemp) : nil
        
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "h:mm a"
        let observedLabel = "Updated \(timeFmt.string(from: Date()))"
        
        return CurrentVolleyballWeather(
            courtLocation: court,
            tempF: tempF,
            feelsLikeF: feelsLikeF,
            windMph: windMph,
            windGustsMph: windGustsMph,
            windDirectionLabel: windDir,
            humidityPct: humidityPct,
            uvIndex: matchedUV,
            precipProb: matchedPrecipProb,
            precipInch: precipInch,
            waterTempF: waterTempF,
            conditionEmoji: isDay ? emoji : (code <= 1 ? "🌙" : emoji),
            conditionText: text,
            highTempF: days.first?.tempMax ?? tempF,
            lowTempF: days.first?.tempMin ?? tempF,
            observedAtLabel: observedLabel,
            isDay: isDay
        )
    }
    
    private func fallbackCurrentWeather(for court: String, days: [DailyVolleyballWeather]) -> CurrentVolleyballWeather {
        let today = days.first
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "h:mm a"
        return CurrentVolleyballWeather(
            courtLocation: court,
            tempF: today?.tempAvg ?? 68,
            feelsLikeF: today?.tempAvg ?? 68,
            windMph: today?.windMax ?? 8,
            windGustsMph: (today?.windMax ?? 8) + 2,
            windDirectionLabel: "NW",
            humidityPct: 62,
            uvIndex: today?.uvMax ?? 3.0,
            precipProb: 0,
            precipInch: 0.0,
            waterTempF: nil,
            conditionEmoji: today?.conditionEmoji ?? "🌤️",
            conditionText: today?.conditionText ?? "Clear",
            highTempF: today?.tempMax ?? 72,
            lowTempF: today?.tempMin ?? 56,
            observedAtLabel: "Updated \(timeFmt.string(from: Date()))",
            isDay: true
        )
    }
    
    private func parseWeeklyForecast(from response: OpenMeteoResponse, court: String, coords: (lat: Double, lon: Double), marineResponse: OpenMeteoMarineResponse?) -> [DailyVolleyballWeather] {
        guard let daily = response.daily, let times = daily.time, !times.isEmpty else {
            return fallbackWeeklyForecast(for: court)
        }
        
        let showWaterTemp = Self.isNearBeachOrWaterSensor(coords: coords, marineResponse: marineResponse)
        var marineTempMap: [String: Int] = [:]
        if let mHourly = marineResponse?.hourly,
           let mTimes = mHourly.time,
           let mTemps = mHourly.sea_surface_temperature {
            for (idx, tStr) in mTimes.enumerated() where idx < mTemps.count {
                if let sst = mTemps[idx] {
                    marineTempMap[tStr] = Int(sst.rounded())
                }
            }
        }
        let defaultCoastalWaterTemp = coords.lat <= 35.0 ? 64 : 59
        
        var days: [DailyVolleyballWeather] = []
        let isoFormatter = DateFormatter()
        isoFormatter.dateFormat = "yyyy-MM-dd"
        isoFormatter.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        
        let displayFormatter = DateFormatter()
        displayFormatter.dateFormat = "MMM d"
        displayFormatter.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.dateFormat = "EEE"
        weekdayFormatter.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        
        let fullFormatter = DateFormatter()
        fullFormatter.dateFormat = "EEEE, MMM d"
        fullFormatter.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        
        let isoTimeFormatter = DateFormatter()
        isoTimeFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        isoTimeFormatter.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        
        let sunTimeFormatter = DateFormatter()
        sunTimeFormatter.dateFormat = "h:mm a"
        sunTimeFormatter.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        
        let hourLabelFormatter = DateFormatter()
        hourLabelFormatter.dateFormat = "h a"
        hourLabelFormatter.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        
        let hourly = response.hourly
        let hTimes = hourly?.time ?? []
        
        for (i, dateStr) in times.prefix(7).enumerated() {
            let d = isoFormatter.date(from: dateStr) ?? Date()
            let dayName: String
            if i == 0 { dayName = "Today" }
            else if i == 1 { dayName = "Tomorrow" }
            else { dayName = weekdayFormatter.string(from: d) }
            
            let dateFormatted = displayFormatter.string(from: d)
            let fullTitle = fullFormatter.string(from: d)
            
            let tMax = (i < (daily.temperature_2m_max?.count ?? 0)) ? Int(daily.temperature_2m_max![i].rounded()) : 74
            let tMin = (i < (daily.temperature_2m_min?.count ?? 0)) ? Int(daily.temperature_2m_min![i].rounded()) : 56
            let tAvg = (tMax + tMin) / 2
            let wMax = (i < (daily.wind_speed_10m_max?.count ?? 0)) ? Int(daily.wind_speed_10m_max![i].rounded()) : 8
            let uvMax = (i < (daily.uv_index_max?.count ?? 0)) ? daily.uv_index_max![i] : 4.0
            let code = (i < (daily.weather_code?.count ?? 0)) ? daily.weather_code![i] : 0
            let (emoji, text) = weatherCodeInterpretation(code)
            
            // Sunrise and Sunset parsing
            let rawSunrise = (i < (daily.sunrise?.count ?? 0)) ? (daily.sunrise?[i] ?? "") : ""
            let rawSunset = (i < (daily.sunset?.count ?? 0)) ? (daily.sunset?[i] ?? "") : ""
            
            let sunriseDate = isoTimeFormatter.date(from: rawSunrise)
            let sunsetDate = isoTimeFormatter.date(from: rawSunset)
            
            let sunriseStr = sunriseDate != nil ? sunTimeFormatter.string(from: sunriseDate!) : "6:56 AM"
            let sunsetStr = sunsetDate != nil ? sunTimeFormatter.string(from: sunsetDate!) : "7:04 PM"
            
            var startHour = 7
            var endHour = 19
            if let sr = sunriseDate {
                startHour = max(5, min(8, Calendar.current.component(.hour, from: sr)))
            }
            if let ss = sunsetDate {
                endHour = max(17, min(21, Calendar.current.component(.hour, from: ss)))
            }
            
            var daylightHours: [HourlyVolleyballWeather] = []
            if let h = hourly {
                for (hIdx, hTimeStr) in hTimes.enumerated() {
                    guard hTimeStr.hasPrefix(dateStr) else { continue }
                    if let hDate = isoTimeFormatter.date(from: hTimeStr) {
                        let hour24 = Calendar.current.component(.hour, from: hDate)
                        if hour24 >= startHour && hour24 <= endHour {
                            let hTemp = (hIdx < h.temperature_2m.count) ? Int(h.temperature_2m[hIdx].rounded()) : tAvg
                            let hWind = (hIdx < h.wind_speed_10m.count) ? Int(h.wind_speed_10m[hIdx].rounded()) : 6
                            let hUv = (hIdx < h.uv_index.count) ? h.uv_index[hIdx] : 2.0
                            let hCode = (hIdx < h.weather_code.count) ? h.weather_code[hIdx] : code
                            let hPrecipProb: Int = {
                                if let probs = h.precipitation_probability, hIdx < probs.count, let p = probs[hIdx] {
                                    return p
                                }
                                return hCode >= 51 ? 60 : 0
                            }()
                            let hPrecipInch: Double = {
                                if let precips = h.precipitation, hIdx < precips.count, let val = precips[hIdx] {
                                    return val
                                }
                                return 0.0
                            }()
                            let hWaterTemp: Int? = showWaterTemp ? (marineTempMap[hTimeStr] ?? defaultCoastalWaterTemp) : nil
                            let (hEmoji, hText) = weatherCodeInterpretation(hCode)
                            let hLabel = hourLabelFormatter.string(from: hDate)
                            
                            daylightHours.append(HourlyVolleyballWeather(
                                timeStr: hTimeStr,
                                hourLabel: hLabel,
                                hour24: hour24,
                                temp: hTemp,
                                windMph: hWind,
                                uvIndex: hUv,
                                precipProb: hPrecipProb,
                                precipInch: hPrecipInch,
                                waterTempF: hWaterTemp,
                                conditionEmoji: hEmoji,
                                conditionText: hText
                            ))
                        }
                    }
                }
            }
            
            days.append(DailyVolleyballWeather(
                courtLocation: court,
                dateIndex: i,
                dateStr: dateStr,
                dayName: dayName,
                dateFormatted: dateFormatted,
                fullDayTitle: fullTitle,
                tempMax: tMax,
                tempMin: tMin,
                tempAvg: tAvg,
                windMax: wMax,
                uvMax: uvMax,
                conditionEmoji: emoji,
                conditionText: text,
                sunrise: sunriseStr,
                sunset: sunsetStr,
                daylightHours: daylightHours
            ))
        }
        
        return days.isEmpty ? fallbackWeeklyForecast(for: court) : days
    }
    
    private func fallbackWeeklyForecast(for court: String) -> [DailyVolleyballWeather] {
        var days: [DailyVolleyballWeather] = []
        let baseTemps = [72, 70, 75, 78, 82, 69, 71]
        let baseWinds = [7, 9, 8, 12, 16, 6, 8]
        let baseUVs = [3.8, 4.2, 3.5, 4.8, 5.2, 3.2, 3.9]
        let emojis = ["☀️", "🌤️", "☀️", "🌤️", "💨", "☀️", "🌤️"]
        let texts = ["Sunny", "Mostly Sunny", "Clear", "Partly Cloudy", "Breezy & Sunny", "Clear", "Sunny"]
        
        let calendar = Calendar.current
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.dateFormat = "EEE"
        let displayFormatter = DateFormatter()
        displayFormatter.dateFormat = "MMM d"
        let fullFormatter = DateFormatter()
        fullFormatter.dateFormat = "EEEE, MMM d"
        
        let sampleTemps = [60, 63, 67, 70, 72, 74, 75, 76, 74, 72, 70, 67, 63]
        let sampleWinds = [4, 5, 6, 7, 8, 9, 10, 11, 12, 10, 8, 6, 5]
        let sampleUvs = [0.5, 1.2, 2.2, 3.4, 4.2, 4.8, 5.0, 4.5, 3.5, 2.5, 1.5, 0.6, 0.1]
        let sampleHours = [7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19]
        
        for i in 0..<7 {
            let d = calendar.date(byAdding: .day, value: i, to: Date()) ?? Date()
            let dayName = i == 0 ? "Today" : (i == 1 ? "Tomorrow" : weekdayFormatter.string(from: d))
            let dateFormatted = displayFormatter.string(from: d)
            let fullTitle = fullFormatter.string(from: d)
            let tMax = baseTemps[i]
            let tMin = tMax - 16
            
            var daylightHours: [HourlyVolleyballWeather] = []
            for hIdx in 0..<sampleHours.count {
                let h24 = sampleHours[hIdx]
                let ampm = h24 >= 12 ? "PM" : "AM"
                let h12 = h24 % 12 == 0 ? 12 : h24 % 12
                daylightHours.append(HourlyVolleyballWeather(
                    timeStr: "day-\(i)-h\(h24)",
                    hourLabel: "\(h12) \(ampm)",
                    hour24: h24,
                    temp: sampleTemps[hIdx],
                    windMph: min(baseWinds[i] + (sampleWinds[hIdx] - 8), 20),
                    uvIndex: sampleUvs[hIdx],
                    conditionEmoji: sampleWinds[hIdx] > 11 ? "💨" : (h24 == 19 ? "🌅" : emojis[i]),
                    conditionText: sampleWinds[hIdx] > 11 ? "Breezy" : (h24 == 19 ? "Sunset" : texts[i])
                ))
            }
            
            days.append(DailyVolleyballWeather(
                courtLocation: court,
                dateIndex: i,
                dateStr: "day-\(i)",
                dayName: dayName,
                dateFormatted: dateFormatted,
                fullDayTitle: fullTitle,
                tempMax: tMax,
                tempMin: tMin,
                tempAvg: (tMax + tMin) / 2,
                windMax: baseWinds[i],
                uvMax: baseUVs[i],
                conditionEmoji: emojis[i],
                conditionText: texts[i],
                sunrise: "6:56 AM",
                sunset: "7:04 PM",
                daylightHours: daylightHours
            ))
        }
        return days
    }
    
    private func parseClosestHour(from response: OpenMeteoResponse, court: String, targetDate: Date) -> BeachWeatherForecast {
        guard let hourly = response.hourly else {
            return fallbackForecast(for: court, on: targetDate)
        }
        let times = hourly.time
        guard !times.isEmpty else {
            return fallbackForecast(for: court, on: targetDate)
        }
        
        // Match format "2026-09-06T10:00"
        let isoFormatter = DateFormatter()
        isoFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        isoFormatter.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        
        var bestIdx = 0
        var minDiff: TimeInterval = .infinity
        
        for (i, tStr) in times.enumerated() {
            if let d = isoFormatter.date(from: tStr) {
                let diff = abs(d.timeIntervalSince(targetDate))
                if diff < minDiff {
                    minDiff = diff
                    bestIdx = i
                }
            }
        }
        
        let temp = (bestIdx < hourly.temperature_2m.count) ? Int(hourly.temperature_2m[bestIdx].rounded()) : 72
        let uv = (bestIdx < hourly.uv_index.count) ? hourly.uv_index[bestIdx] : 5.0
        let wind = (bestIdx < hourly.wind_speed_10m.count) ? Int(hourly.wind_speed_10m[bestIdx].rounded()) : 8
        let code = (bestIdx < hourly.weather_code.count) ? hourly.weather_code[bestIdx] : 0
        
        let (emoji, text) = weatherCodeInterpretation(code)
        
        return BeachWeatherForecast(
            courtLocation: court,
            dateSlot: times[bestIdx],
            tempF: temp,
            uvIndex: uv,
            windMph: wind,
            conditionEmoji: emoji,
            conditionText: text
        )
    }
    
    private func fallbackForecast(for court: String, on date: Date) -> BeachWeatherForecast {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: date)
        
        // Reasonable daylight coastal beach volleyball averages
        let temp: Int
        let uv: Double
        let wind: Int
        
        if hour < 11 {
            temp = 65
            uv = 3.5
            wind = 5
        } else if hour < 16 {
            temp = 73
            uv = 7.0
            wind = 9
        } else {
            temp = 68
            uv = 2.0
            wind = 8
        }
        
        return BeachWeatherForecast(
            courtLocation: court,
            dateSlot: "avg",
            tempF: temp,
            uvIndex: uv,
            windMph: wind,
            conditionEmoji: "☀️",
            conditionText: "Seasonal Average"
        )
    }
    
    private func weatherCodeInterpretation(_ code: Int) -> (String, String) {
        switch code {
        case 0:
            return ("☀️", "Sunny")
        case 1, 2:
            return ("🌤️", "Mostly Sunny")
        case 3:
            return ("☁️", "Overcast")
        case 45, 48:
            return ("🌫️", "Foggy")
        case 51...55:
            return ("🌦️", "Light Drizzle")
        case 61...65:
            return ("🌧️", "Rain")
        case 80...82:
            return ("🌧️", "Rain Showers")
        case 95...99:
            return ("⛈️", "Thunderstorm")
        default:
            return ("☀️", "Clear")
        }
    }
}

// MARK: - Open-Meteo Decodable Schema
fileprivate struct OpenMeteoResponse: Decodable {
    let current: OpenMeteoCurrent?
    let hourly: OpenMeteoHourly?
    let daily: OpenMeteoDaily?
}

fileprivate struct OpenMeteoCurrent: Decodable {
    let time: String?
    let temperature_2m: Double?
    let apparent_temperature: Double?
    let relative_humidity_2m: Double?
    let weather_code: Int?
    let wind_speed_10m: Double?
    let wind_gusts_10m: Double?
    let wind_direction_10m: Double?
    let precipitation: Double?
    let is_day: Int?
}

fileprivate struct OpenMeteoDaily: Decodable {
    let time: [String]?
    let weather_code: [Int]?
    let temperature_2m_max: [Double]?
    let temperature_2m_min: [Double]?
    let uv_index_max: [Double]?
    let wind_speed_10m_max: [Double]?
    let sunrise: [String]?
    let sunset: [String]?
}

fileprivate struct OpenMeteoHourly: Decodable {
    let time: [String]
    let temperature_2m: [Double]
    let uv_index: [Double]
    let wind_speed_10m: [Double]
    let weather_code: [Int]
    let precipitation_probability: [Int?]?
    let precipitation: [Double?]?
}

fileprivate struct OpenMeteoMarineResponse: Decodable {
    struct MarineHourly: Decodable {
        let time: [String]?
        let sea_surface_temperature: [Double?]?
    }
    let latitude: Double?
    let longitude: Double?
    let elevation: Double?
    let hourly: MarineHourly?
}

@MainActor
fileprivate final class GPSOneShotHelper: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocationCoordinate2D, Error>?
    
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }
    
    func requestCurrentCoordinate() async throws -> CLLocationCoordinate2D {
        if let existing = manager.location, abs(existing.timestamp.timeIntervalSinceNow) < 120 {
            return existing.coordinate
        }
        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            let status = manager.authorizationStatus
            switch status {
            case .notDetermined:
                manager.requestWhenInUseAuthorization()
            case .authorizedWhenInUse, .authorizedAlways:
                manager.requestLocation()
            case .denied, .restricted:
                self.continuation = nil
                cont.resume(throwing: NSError(
                    domain: "WeatherService",
                    code: 403,
                    userInfo: [NSLocalizedDescriptionKey: "Location permission denied. Enable Location in Settings or type an address / ZIP code."]
                ))
            @unknown default:
                manager.requestLocation()
            }
        }
    }
    
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.continuation != nil else { return }
            let status = self.manager.authorizationStatus
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.requestLocation()
            } else if status == .denied || status == .restricted {
                let cont = self.continuation
                self.continuation = nil
                cont?.resume(throwing: NSError(
                    domain: "WeatherService",
                    code: 403,
                    userInfo: [NSLocalizedDescriptionKey: "Location permission denied. Enable Location in Settings or type an address / ZIP code."]
                ))
            }
        }
    }
    
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coord = locations.last?.coordinate else { return }
        Task { @MainActor in
            let cont = self.continuation
            self.continuation = nil
            cont?.resume(returning: coord)
        }
    }
    
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            let cont = self.continuation
            self.continuation = nil
            cont?.resume(throwing: error)
        }
    }
}
