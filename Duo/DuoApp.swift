//
//  DuoApp.swift
//  Duo
//

import SwiftUI

@main
struct DuoApp: App {
    @UIApplicationDelegateAdaptor(DuoAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            DiscordRootView()
        }
    }
}
