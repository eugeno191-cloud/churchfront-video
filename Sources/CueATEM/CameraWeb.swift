import Foundation

// The settings of a FoMaKo camera's own tracking. VISCA only turns it on and off; the rest is on
// the camera's web page, so this asks the way that page does.

/// One of the settings under AI Tracking on the camera's web page. The names and numbers are the page's.
public enum TrackingSetting: String, CaseIterable {
    case body, speed, headSpace, sensitivity, placement, autoZoom, autoTilt

    public var label: String {
        switch self {
        case .body: return "Body"
        case .speed: return "Speed"
        case .headSpace: return "Head space"
        case .sensitivity: return "Sensitivity"
        case .placement: return "Placement"
        case .autoZoom: return "Auto zoom"
        case .autoTilt: return "Auto tilt"
        }
    }

    public struct Choice: Hashable { public let name: String; public let value: Int }

    /// What it can be set to, in the order to show them: small to large, slow to fast.
    public var choices: [Choice] {
        func list(_ c: (String, Int)...) -> [Choice] { c.map { Choice(name: $0.0, value: $0.1) } }
        switch self {
        case .body: return list(("Close", 1), ("Half", 0), ("Full", 2))
        case .speed: return list(("Slow", 2), ("Med", 1), ("Fast", 0))
        case .headSpace: return list(("5/10", 0), ("6/10", 1), ("7/10", 2), ("8/10", 3), ("9/10", 4))
        case .sensitivity: return list(("Low", 2), ("Med", 1), ("High", 0))
        case .placement: return list(("Left", 0), ("Middle", 1), ("Right", 2))
        case .autoZoom, .autoTilt: return list(("Off", 0), ("On", 1))
        }
    }

    private var key: String {
        switch self {
        case .body: return "nBodyPos"
        case .speed: return "nSpeed"
        case .headSpace: return "nHeadRoomRatio"
        case .sensitivity: return "nSensitivity"
        case .placement: return "nCenterPos"
        case .autoZoom: return "bAutoZoom"
        case .autoTilt: return "bAutoTilt"
        }
    }

    func change(_ value: Int) -> [String: Any] { self == .body ? [key: ["emBodyPosMod": value]] : [key: value] }

    func read(_ d: [String: Any]) -> Int? {
        self == .body ? (d[key] as? [String: Any])?["emBodyPosMod"] as? Int : d[key] as? Int
    }
}

/// What a camera says about its own tracking. Settings it doesn't have are left out.
public struct CameraTrackingSettings: Equatable {
    public var on: Bool
    /// The page's Click Track: the camera follows whoever it's pointed to.
    public var clickToFollow: Bool
    public var values: [TrackingSetting: Int]

    /// Nil unless the camera's answer is one it calls good.
    init?(_ answer: Data) {
        guard let top = try? JSONSerialization.jsonObject(with: answer) as? [String: Any], top["nRetVal"] as? Int == 0,
              let d = top["stValue"] as? [String: Any], let on = d["bEnable"] as? Int else { return nil }
        self.on = on != 0
        clickToFollow = ((d["stSelect"] as? [String: Any])?["bEnable"] as? Int ?? 0) != 0
        values = [:]
        for s in TrackingSetting.allCases { values[s] = s.read(d) }
    }
}

/// Talks to the camera's web page. It never signs in, and reads only the tracking settings.
struct CameraWeb {
    enum Answer { case ok, refused, login, silent }
    var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 2
        c.httpMaximumConnectionsPerHost = 1
        return URLSession(configuration: c)
    }()

    static func url(_ host: String, _ command: [String: Any]) -> URL? {
        guard let json = try? JSONSerialization.data(withJSONObject: command, options: [.sortedKeys]),
              let q = String(decoding: json, as: UTF8.self).addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "http://\(host)/ajaxcom?szCmd=\(q)")
    }

    /// Calls back on main.
    private func post(_ host: String, _ command: [String: Any], _ done: @escaping (Data?, Int) -> Void) {
        guard let url = Self.url(host, command) else { done(nil, 0); return }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        session.dataTask(with: r) { data, resp, _ in
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async { done(status == 200 ? data : nil, status) }
        }.resume()
    }

    func read(_ host: String, _ done: @escaping (CameraTrackingSettings?) -> Void) {
        post(host, ["GetEnv": ["MonoTracking": ["nChannel": -1]]]) { data, _ in done(data.flatMap(CameraTrackingSettings.init)) }
    }

    func change(_ host: String, _ what: [String: Any], _ done: @escaping (Answer) -> Void) {
        post(host, ["SetEnv": ["MonoTracking": what]]) { data, status in
            if status == 0 { done(.silent); return }
            if status == 401 || status == 403 { done(.login); return }
            let top = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done(top?["nRetVal"] as? Int == 0 ? .ok : .refused)
        }
    }
}
