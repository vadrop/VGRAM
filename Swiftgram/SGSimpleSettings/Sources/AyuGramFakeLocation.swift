import Foundation

public enum AyuGramFakeLocation {
    public static let didChange = Notification.Name("AyuGram.FakeLocation.didChange")

    public struct Point: Equatable {
        public var latitude: Double
        public var longitude: Double
        public var title: String

        public init(latitude: Double, longitude: Double, title: String) {
            self.latitude = latitude
            self.longitude = longitude
            self.title = title
        }
    }

    private static let enabledKey = "ayugram.fakeLocation.enabled"
    private static let latitudeKey = "ayugram.fakeLocation.latitude"
    private static let longitudeKey = "ayugram.fakeLocation.longitude"
    private static let titleKey = "ayugram.fakeLocation.title"

    public static var isEnabled: Bool {
        get {
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: enabledKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static var point: Point? {
        get {
            let defaults = UserDefaults.standard
            guard let latitude = defaults.object(forKey: latitudeKey) as? Double, let longitude = defaults.object(forKey: longitudeKey) as? Double else {
                return nil
            }
            guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90.0, abs(longitude) <= 180.0 else {
                return nil
            }
            return Point(latitude: latitude, longitude: longitude, title: defaults.string(forKey: titleKey) ?? "")
        }
        set {
            let defaults = UserDefaults.standard
            if let newValue {
                defaults.set(newValue.latitude, forKey: latitudeKey)
                defaults.set(newValue.longitude, forKey: longitudeKey)
                defaults.set(newValue.title, forKey: titleKey)
            } else {
                defaults.removeObject(forKey: latitudeKey)
                defaults.removeObject(forKey: longitudeKey)
                defaults.removeObject(forKey: titleKey)
            }
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static var activePoint: Point? {
        guard isEnabled else {
            return nil
        }
        return point
    }

    public static func jittered(_ point: Point, maxDistance: Double = 3.0) -> (latitude: Double, longitude: Double) {
        let distance = Double.random(in: 0.3 ... max(0.3, maxDistance))
        let bearing = Double.random(in: 0.0 ..< 2.0 * Double.pi)
        let metersPerDegree = 111_320.0
        let latitudeScale = max(0.01, cos(point.latitude * Double.pi / 180.0))
        let latitude = point.latitude + distance * cos(bearing) / metersPerDegree
        let longitude = point.longitude + distance * sin(bearing) / (metersPerDegree * latitudeScale)
        return (min(90.0, max(-90.0, latitude)), longitude)
    }

    public static func coordinateText(_ point: Point) -> String {
        return String(format: "%.5f, %.5f", point.latitude, point.longitude)
    }
}
