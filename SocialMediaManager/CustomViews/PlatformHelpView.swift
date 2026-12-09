//
//  PlatformHelpView.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//
//  Step-by-step setup instructions for a single social platform,
//  presented as a sheet from SettingsView.

import SwiftUI

struct PlatformHelpView: View {
    let platform: SocialPlatform
    @Environment(\.dismiss) private var dismiss

    private var content: PlatformHelpContent {
        PlatformHelpContent.content(for: platform)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(content.introduction)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 12) {
                        // Audit A14: ONE Text element per step — an accent-colored
                        // "N." prefix replaces the numbered circle. (Measured: container
                        // .combine/.ignore + accessibilityHidden all left the 22pt
                        // circles as separate XCUITest elements, while the container
                        // label applied — a single concatenated Text with an explicit
                        // label is the structure that reliably yields one element.)
                        ForEach(Array(content.steps.enumerated()), id: \.offset) { index, step in
                            (Text("\(index + 1). ").fontWeight(.semibold).foregroundStyle(Color.accentColor)
                                + Text(step))
                                .font(.subheadline)
                                .accessibilityLabel(
                                    String(format: AppStrings.PlatformHelp.stepLabel, index + 1, step))
                        }
                    }

                    if let note = content.note {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle")
                            Text(note)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(.rect(cornerRadius: 10))
                    }

                    Link(destination: content.portalURL) {
                        Label(content.portalLinkLabel, systemImage: "arrow.up.right.square")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            }
            .navigationTitle(content.title)
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.PlatformHelp.doneButton) {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    PlatformHelpView(platform: .telegram)
}