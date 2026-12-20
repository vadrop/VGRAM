import Foundation
import CoreLocation
import SwiftSignalKit
import SGSimpleSettings

public enum DeviceLocationMode: Int32 {
    case preciseForeground = 0
    case preciseAlways = 1
}

private final class DeviceLocationSubscriber {
    let id: Int32
    let mode: DeviceLocationMode
    let update: (CLLocation, Double?) -> Void
    
    init(id: Int32, mode: DeviceLocationMode, update: @escaping (CLLocation, Double?) -> Void) {
        self.id = id
        self.mode = mode
        self.update = update
    }
}

private func getTopMode(subscribers: [DeviceLocationSubscriber]) -> DeviceLocationMode? {
    var mode: DeviceLocationMode?
    for subscriber in subscribers {
        if mode == nil || subscriber.mode.rawValue > mode!.rawValue {
            mode = subscriber.mode
        }
    }
    return mode
}

public final class DeviceLocationManager: NSObject {
    private let queue: Queue
    private let log: ((String) -> Void)?
    
    private let manager: CLLocationManager
    private var requestedAuthorization = false
    
    private var nextSubscriberId: Int32 = 0
    private var subscribers: [DeviceLocationSubscriber] = []
    private var currentTopMode: DeviceLocationMode?
    
    private var currentLocation: CLLocation?
    private var currentHeading: CLHeading?
    
    private var fakeObserver: NSObjectProtocol?
    private var fakeTimer: SwiftSignalKit.Timer?
    private var lastFakeLocation: CLLocation?
    private var lastFakeTimestamp: Double = 0.0

    public init(queue: Queue, log: ((String) -> Void)? = nil) {
        assert(queue.isCurrent())
        
        self.queue = queue
        self.log = log
        self.manager = CLLocationManager()
        
        super.init()
        
        self.manager.delegate = self
        self.manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        self.manager.distanceFilter = kCLDistanceFilterNone
        self.manager.activityType = .other
        self.manager.pausesLocationUpdatesAutomatically = false
        self.manager.headingFilter = 2.0
        if #available(iOS 11.0, *) {
            self.manager.showsBackgroundLocationIndicator = true
        }

        self.fakeObserver = NotificationCenter.default.addObserver(forName: AyuGramFakeLocation.didChange, object: nil, queue: nil, using: { [weak self] _ in
            queue.async {
                self?.fakeSettingsUpdated()
            }
        })
    }

    deinit {
        if let fakeObserver = self.fakeObserver {
            NotificationCenter.default.removeObserver(fakeObserver)
        }
        self.fakeTimer?.invalidate()
    }

    private func makeFakeLocation(fresh: Bool) -> CLLocation? {
        guard let point = AyuGramFakeLocation.activePoint else {
            self.lastFakeLocation = nil
            return nil
        }
        if !fresh, let lastFakeLocation = self.lastFakeLocation {
            return lastFakeLocation
        }
        let jittered = AyuGramFakeLocation.jittered(point)
        let location = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: jittered.latitude, longitude: jittered.longitude),
            altitude: 0.0,
            horizontalAccuracy: Double.random(in: 5.0 ... 12.0),
            verticalAccuracy: -1.0,
            course: -1.0,
            speed: 0.0,
            timestamp: Date()
        )
        self.lastFakeLocation = location
        self.lastFakeTimestamp = CFAbsoluteTimeGetCurrent()
        return location
    }

    private func emitFakeLocation(fresh: Bool) {
        assert(self.queue.isCurrent())

        guard self.currentTopMode != nil, let location = self.makeFakeLocation(fresh: fresh) else {
            return
        }
        let heading = self.currentHeading?.effectiveHeading
        for subscriber in self.subscribers {
            subscriber.update(location, heading)
        }
    }

    private func updateFakeTimer() {
        assert(self.queue.isCurrent())

        if self.currentTopMode != nil && AyuGramFakeLocation.activePoint != nil {
            if self.fakeTimer == nil {
                let timer = SwiftSignalKit.Timer(timeout: 8.0, repeat: true, completion: { [weak self] in
                    guard let self else {
                        return
                    }
                    if CFAbsoluteTimeGetCurrent() - self.lastFakeTimestamp >= 6.0 {
                        self.emitFakeLocation(fresh: true)
                    }
                }, queue: self.queue)
                self.fakeTimer = timer
                timer.start()
            }
        } else {
            self.fakeTimer?.invalidate()
            self.fakeTimer = nil
        }
    }

    private func fakeSettingsUpdated() {
        assert(self.queue.isCurrent())

        self.updateFakeTimer()
        guard self.currentTopMode != nil else {
            return
        }
        if AyuGramFakeLocation.activePoint != nil {
            self.emitFakeLocation(fresh: true)
        } else {
            self.lastFakeLocation = nil
            if let currentLocation = self.currentLocation {
                for subscriber in self.subscribers {
                    subscriber.update(currentLocation, self.currentHeading?.effectiveHeading)
                }
            }
        }
    }
    
    public func push(mode: DeviceLocationMode, updated: @escaping (CLLocation, Double?) -> Void) -> Disposable {
        assert(self.queue.isCurrent())
        
        let id = self.nextSubscriberId
        self.nextSubscriberId += 1
        self.subscribers.append(DeviceLocationSubscriber(id: id, mode: mode, update: updated))
        
        if AyuGramFakeLocation.activePoint != nil {
            if let fakeLocation = self.makeFakeLocation(fresh: false) {
                updated(fakeLocation, self.currentHeading?.effectiveHeading)
            }
        } else if let currentLocation = self.currentLocation {
            updated(currentLocation, self.currentHeading?.magneticHeading)
        }
        
        self.updateTopMode()
        
        let queue = self.queue
        return ActionDisposable { [weak queue, weak self] in
            if let queue = queue {
                queue.async {
                    if let strongSelf = self {
                        loop: for i in 0 ..< strongSelf.subscribers.count {
                            if strongSelf.subscribers[i].id == id {
                                strongSelf.subscribers.remove(at: i)
                                break loop
                            }
                        }
                        
                        strongSelf.updateTopMode()
                    }
                }
            }
        }
    }
    
    private func updateTopMode() {
        assert(self.queue.isCurrent())
        
        let previousTopMode = self.currentTopMode
        let topMode = getTopMode(subscribers: self.subscribers)
        if topMode != previousTopMode {
            self.currentTopMode = topMode
            if let topMode = topMode {
                self.log?("setting mode \(topMode)")
                switch topMode {
                case .preciseForeground:
                    self.manager.allowsBackgroundLocationUpdates = false
                case .preciseAlways:
                    self.manager.allowsBackgroundLocationUpdates = true
                }
                
                if previousTopMode == nil {
                    if !self.requestedAuthorization {
                        self.requestedAuthorization = true
                        self.manager.requestAlwaysAuthorization()
                    }

                    self.manager.startUpdatingLocation()
                    self.manager.startUpdatingHeading()
                }
            } else {
                self.currentLocation = nil
                self.lastFakeLocation = nil
                self.manager.stopUpdatingLocation()
                self.log?("stopped")
            }
        }
        self.updateFakeTimer()
    }
}

extension CLHeading {
    var effectiveHeading: Double? {
        if self.headingAccuracy < 0.0 {
            return nil
        }
        if self.trueHeading > 0.0 {
            return self.trueHeading
        } else {
            return self.magneticHeading
        }
    }
}

extension DeviceLocationManager: CLLocationManagerDelegate {
    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        assert(self.queue.isCurrent())
        
        if let location = locations.first {
            if self.currentTopMode != nil {
                self.currentLocation = location
                if AyuGramFakeLocation.activePoint != nil {
                    self.emitFakeLocation(fresh: CFAbsoluteTimeGetCurrent() - self.lastFakeTimestamp >= 3.0)
                    return
                }
                for subscriber in self.subscribers {
                    subscriber.update(location, self.currentHeading?.effectiveHeading)
                }
            }
        }
    }
    
    public func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        assert(self.queue.isCurrent())
        
        if self.currentTopMode != nil {
            self.currentHeading = newHeading
            if AyuGramFakeLocation.activePoint != nil {
                self.emitFakeLocation(fresh: false)
                return
            }
            if let currentLocation = self.currentLocation {
                for subscriber in self.subscribers {
                    subscriber.update(currentLocation, newHeading.effectiveHeading)
                }
            }
        }
    }
}

public func currentLocationManagerCoordinate(manager: DeviceLocationManager, timeout timeoutValue: Double) -> Signal<CLLocationCoordinate2D?, NoError> {
    return (
        Signal { subscriber in
            let disposable = manager.push(mode: .preciseForeground, updated: { location, _ in
                subscriber.putNext(location.coordinate)
                subscriber.putCompletion()
            })
            return disposable
        }
        |> runOn(Queue.mainQueue())
    )
    |> timeout(timeoutValue, queue: Queue.mainQueue(), alternate: .single(nil))
}
