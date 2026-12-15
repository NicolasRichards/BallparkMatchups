import Foundation
import CoreLocation

enum LocationResult {
    /// `isPrecise` is false when Precise Location is off. That fix can be
    /// kilometres out, far beyond the venue match radius.
    case success(CLLocationCoordinate2D, isPrecise: Bool)
    case denied
    case failed(Error?)
    case timeout
}

@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<LocationResult, Never>?
    private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var authTimeoutTask: Task<Void, Never>?
    private var accuracyContinuation: CheckedContinuation<Void, Never>?
    private var accuracyTimeoutTask: Task<Void, Never>?

    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        authorizationStatus = manager.authorizationStatus
    }

    // MARK: - Public API

    var isAuthorized: Bool {
        [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
    }

    var isPrecise: Bool { isAuthorized && manager.accuracyAuthorization == .fullAccuracy }

    func requestLocation() async -> LocationResult {
        switch manager.authorizationStatus {
        case .denied, .restricted:
            return .denied
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
            // Wait for authorization
            let authResult = await waitForAuthorization()
            if authResult == .denied || authResult == .restricted {
                return .denied
            }
        default:
            break
        }

        if manager.accuracyAuthorization == .reducedAccuracy {
            await requestTemporaryFullAccuracy()
        }

        // If a previous request is still pending, resolve it before storing a new
        // continuation — overwriting it would strand the earlier caller forever.
        if let pending = continuation {
            timeoutTask?.cancel()
            continuation = nil
            pending.resume(returning: .failed(nil))
        }

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            self.startTimeout()
            self.manager.requestLocation()
        }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Oldest first, so the last one is where the user is now
        guard let location = locations.last else { return }
        let isPrecise = manager.accuracyAuthorization == .fullAccuracy
        Task { @MainActor in
            self.timeoutTask?.cancel()
            self.continuation?.resume(returning: .success(location.coordinate, isPrecise: isPrecise))
            self.continuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.timeoutTask?.cancel()
            self.continuation?.resume(returning: .failed(error))
            self.continuation = nil
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            guard status != .notDetermined, let pending = self.authContinuation else { return }
            self.authTimeoutTask?.cancel()
            self.authContinuation = nil
            pending.resume(returning: status)
        }
    }

    // MARK: - Private

    /// Asks for precise location for this session; the key names the purpose
    /// string in Info.plist's NSLocationTemporaryUsageDescriptionDictionary.
    ///
    /// Gives up after a minute and carries on with what there is, for the same
    /// reason as `waitForAuthorization`: "Detecting location…" has no way out.
    private func requestTemporaryFullAccuracy() async {
        finishAccuracyRequest()
        accuracyTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled else { return }
            self?.finishAccuracyRequest()
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            accuracyContinuation = cont
            manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "BallparkDetection") { @Sendable [weak self] _ in
                Task { @MainActor in self?.finishAccuracyRequest() }
            }
        }
    }

    private func finishAccuracyRequest() {
        accuracyTimeoutTask?.cancel()
        let pending = accuracyContinuation
        accuracyContinuation = nil
        pending?.resume()
    }

    private func startTimeout() {
        timeoutTask = Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)  // 8s
            guard !Task.isCancelled else { return }
            self.continuation?.resume(returning: .timeout)
            self.continuation = nil
        }
    }

    /// Waits for the delegate to report the user's choice.
    ///
    /// This used to poll every 200ms and give up after 6 seconds, so a slow tap on
    /// Allow produced "Couldn't detect location". The system prompt is modal, so
    /// waiting for the real answer costs nothing.
    private func waitForAuthorization() async -> CLAuthorizationStatus {
        // The user may have answered between requesting and awaiting.
        let current = manager.authorizationStatus
        if current != .notDetermined { return current }

        if let stale = authContinuation {
            authContinuation = nil
            stale.resume(returning: current)
        }

        // Backstop. LocatingView has no cancel button, so if the delegate never
        // fires (the app is backgrounded at the prompt, say) the UI would sit on
        // "Detecting location…" forever. Long enough that a slow tap on Allow is
        // never cut short, which was the bug this method was written to fix.
        authTimeoutTask?.cancel()
        authTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled, let self, let pending = self.authContinuation else { return }
            self.authContinuation = nil
            pending.resume(returning: self.manager.authorizationStatus)
        }

        return await withCheckedContinuation { cont in
            authContinuation = cont
        }
    }
}
