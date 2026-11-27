//
//  iPiliApp.swift
//  iPili
//
//  Created by iCerya on 2026/11/27.
//

import SwiftUI

@main
struct iPiliApp: App {
    private let repository: any VideoRepository = {
        if ProcessInfo.processInfo.arguments.contains("-useSampleData") {
            return SampleVideoRepository()
        }
        return BilibiliVideoRepository()
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.videoRepository, repository)
        }
    }
}
