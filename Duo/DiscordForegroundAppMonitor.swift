import Combine
import Darwin
import Foundation
import UIKit

/// Watches which app is on screen using FrontBoardServices' display layout
/// monitor. Uno is sideloaded, so the private framework is reached through the
/// Objective-C runtime and every lookup fails soft when a piece is missing.
@MainActor
final class DiscordForegroundAppMonitor: ObservableObject {
    static let shared = DiscordForegroundAppMonitor()

    /// Bundle identifier of the app currently on screen, once it settles.
    @Published private(set) var frontAppBundleID: String?
    @Published private(set) var isAvailable = false

    var onChange: ((String?) -> Void)?

    private var monitor: NSObject?
    private var timer: Timer?
    private var pendingBundleID: String?
    private var pendingCount = 0
    private var reportedBundleID: String?
    private var emptyPolls = 0
    private var isRunning = false

    private init() {}

    func start() {
        guard !isRunning else { return }
        isRunning = true
        createMonitorIfNeeded()

        let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        poll()
    }

    func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        pendingBundleID = nil
        pendingCount = 0
    }

    private func createMonitorIfNeeded() {
        guard monitor == nil else { return }
        loadFramework([
            "/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices",
            "/System/Library/Frameworks/FrontBoardServices.framework/FrontBoardServices"
        ])
        guard let configurationClass = NSClassFromString(
            "FBSDisplayLayoutMonitorConfiguration"
        ) as? NSObject.Type,
              let monitorClass = NSClassFromString(
                  "FBSDisplayLayoutMonitor"
              ) as? NSObject.Type else {
            return
        }

        let configurationSelector = NSSelectorFromString(
            "configurationForDefaultMainDisplayMonitor"
        )
        guard configurationClass.responds(to: configurationSelector),
              let configuration = configurationClass
                  .perform(configurationSelector)?
                  .takeUnretainedValue() as? NSObject else {
            return
        }

        let monitorSelector = NSSelectorFromString("monitorWithConfiguration:")
        guard monitorClass.responds(to: monitorSelector),
              let created = monitorClass
                  .perform(monitorSelector, with: configuration)?
                  .takeUnretainedValue() as? NSObject else {
            return
        }

        monitor = created
        emptyPolls = 0
    }

    private func poll() {
        guard isRunning else { return }

        if monitor == nil {
            createMonitorIfNeeded()
        }
        guard let monitor else { return }

        guard let layout = monitor.value(forKey: "currentLayout") as? NSObject else {
            emptyPolls += 1
            if emptyPolls == 12 {
                // The layout service has not answered; start a fresh monitor.
                self.monitor = nil
                createMonitorIfNeeded()
            }
            return
        }
        emptyPolls = 0

        if !isAvailable {
            isAvailable = true
        }

        let candidate = foregroundBundleIdentifier(from: layout)
        handleCandidate(candidate)
    }

    private func foregroundBundleIdentifier(from layout: NSObject) -> String? {
        guard layout.responds(to: NSSelectorFromString("elements")),
              let elements = layout.value(forKey: "elements") as? [AnyObject] else {
            return nil
        }

        var best: (bundleID: String, score: Double)?
        for case let element as NSObject in elements {
            guard element.responds(to: NSSelectorFromString("bundleIdentifier")),
                  let bundleID = element.value(forKey: "bundleIdentifier") as? String,
                  !bundleID.isEmpty else {
                continue
            }

            guard element.responds(to: NSSelectorFromString("isUIApplicationElement")),
                  let isApplication = boolValue(
                      element.value(forKey: "isUIApplicationElement")
                  ),
                  isApplication else {
                continue
            }

            var area: Double = 0
            if element.responds(to: NSSelectorFromString("frame")),
               let frameValue = element.value(forKey: "frame") as? NSValue {
                let frame = frameValue.cgRectValue
                area = Double(max(0, frame.width) * max(0, frame.height))
            }

            var fillsDisplay = false
            if element.responds(to: NSSelectorFromString("fillsDisplayBounds")),
               let value = boolValue(element.value(forKey: "fillsDisplayBounds")) {
                fillsDisplay = value
            }

            var level = 0
            if element.responds(to: NSSelectorFromString("level")),
               let value = element.value(forKey: "level") as? Int {
                level = value
            }

            let score = area + (fillsDisplay ? Double.greatestFiniteMagnitude / 4 : 0)
                + Double(level) * 0.001
            if best == nil || score > best!.score {
                best = (bundleID, score)
            }
        }

        return best?.bundleID
    }

    private func boolValue(_ value: Any?) -> Bool? {
        if let bool = value as? Bool {
            return bool
        }
        if let number = value as? NSNumber {
            return number.boolValue
        }
        return nil
    }

    private func loadFramework(_ paths: [String]) {
        for path in paths where dlopen(path, RTLD_LAZY) != nil {
            return
        }
    }

    private func handleCandidate(_ bundleID: String?) {
        if bundleID != pendingBundleID {
            pendingBundleID = bundleID
            pendingCount = 1
        } else {
            pendingCount += 1
        }

        // Wait for the same app to show up on two polls so transitions between
        // apps do not flicker the presence.
        guard pendingCount >= 2 else { return }
        guard bundleID != reportedBundleID else { return }

        reportedBundleID = bundleID
        frontAppBundleID = bundleID
        onChange?(bundleID)
    }
}

/// Looks up an installed app's display name and whether it is a game through
/// LaunchServices' private workspace, with every call guarded for devices
/// where the sandbox hides it.
@MainActor
enum DiscordInstalledAppLookup {
    struct Info {
        let name: String?
        let isGame: Bool?
    }

    private static var cache: [String: Info] = [:]

    static func info(for bundleID: String) -> Info {
        if let cached = cache[bundleID] {
            return cached
        }
        let info = load(bundleID: bundleID)
        cache[bundleID] = info
        return info
    }

    private static func load(bundleID: String) -> Info {
        for path in [
            "/System/Library/PrivateFrameworks/MobileCoreServices.framework/MobileCoreServices",
            "/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices",
            "/System/Library/Frameworks/LaunchServices.framework/LaunchServices"
        ] where dlopen(path, RTLD_LAZY) != nil {
            break
        }
        guard let workspaceClass = NSClassFromString(
            "LSApplicationWorkspace"
        ) as? NSObject.Type else {
            return Info(name: nil, isGame: nil)
        }
        let workspaceSelector = NSSelectorFromString("defaultWorkspace")
        guard workspaceClass.responds(to: workspaceSelector),
              let workspace = workspaceClass
                  .perform(workspaceSelector)?
                  .takeUnretainedValue() as? NSObject else {
            return Info(name: nil, isGame: nil)
        }

        let proxySelector = NSSelectorFromString("applicationProxyForIdentifier:")
        guard workspace.responds(to: proxySelector),
              let proxy = workspace
                  .perform(proxySelector, with: bundleID as NSString)?
                  .takeUnretainedValue() as? NSObject else {
            return Info(name: nil, isGame: nil)
        }

        var name: String?
        for key in ["localizedName", "itemName", "displayName"] {
            let selector = NSSelectorFromString(key)
            guard proxy.responds(to: selector),
                  let value = proxy.perform(selector)?
                      .takeUnretainedValue() as? String else {
                continue
            }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                name = trimmed
                break
            }
        }

        var isGame: Bool?
        if proxy.responds(to: NSSelectorFromString("isGame")) {
            isGame = (proxy.value(forKey: "isGame") as? Bool)
                ?? (proxy.value(forKey: "isGame") as? NSNumber)?.boolValue
        }

        if isGame == nil,
           proxy.responds(to: NSSelectorFromString("infoDictionary")),
           let plist = proxy.perform(NSSelectorFromString("infoDictionary"))?
               .takeUnretainedValue() as? [String: Any] {
            if let category = plist["LSApplicationCategoryType"] as? String {
                isGame = category.lowercased().contains("games")
            } else if let capabilities = plist["UIRequiredDeviceCapabilities"] as? [String] {
                isGame = capabilities.contains("gamekit")
            }
        }

        return Info(name: name, isGame: isGame)
    }
}
