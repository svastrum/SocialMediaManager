//
//  SocialMediaManagerApp.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-15.
//

import SwiftUI
import SwiftData

@main
struct SocialMediaManagerApp: App {
    let dataContainer = DataContainer()
    
    
    var body: some Scene {
        WindowGroup {

            PostsView()
        }
         .modelContainer(dataContainer.modelContainer)
         .environment(\.appData, dataContainer)
    }
}
