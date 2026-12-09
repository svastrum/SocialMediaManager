//
//  DataContainer.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-16.
//

import Foundation
import SwiftData
import SwiftUI

@Observable
@MainActor
class DataContainer {
    let modelContainer: ModelContainer

    var context: ModelContext {
        modelContainer.mainContext
     }

    init(includeSampleData: Bool = false) {
        let schema = Schema([
            SocialMediaPost.self,
            MediaItem.self,
            PublicationResult.self
          ])

        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: includeSampleData)

        do {
            modelContainer = try ModelContainer(for: schema, configurations: [modelConfiguration])

            if includeSampleData {
                try loadSampleData()
             }
        } catch {
            fatalError("Failed to initialize ModelContainer: \(error)")
         }
     }

    private func loadSampleData() throws {
        for post in SocialMediaPost.sampleData {
            context.insert(post)
         }
     }
}


extension View {
    func sampleDataContainer() -> some View {
        let sampleContainer = DataContainer(includeSampleData: true)
        return self
             .environment(sampleContainer)
             .modelContainer(sampleContainer.modelContainer)
    }
}


// MARK: - Environment Key

private struct AppDataEnvironmentKey: EnvironmentKey {
    static let defaultValue: DataContainer? = nil
}

extension EnvironmentValues {
    var appData: DataContainer? {
        get { self[AppDataEnvironmentKey.self] }
        set { self[AppDataEnvironmentKey.self] = newValue }
     }
}
