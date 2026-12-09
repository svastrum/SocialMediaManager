//
//  SettingsView.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-20.
//

import os
import SwiftUI

private let _settingsLogger = Logger(subsystem: "com.socialmediamanager", category: "SettingsView")

struct SettingsView: View {

     @State private var credentials: [SocialPlatform: PlatformCredential] = [:]
     @State private var helpPlatform: SocialPlatform?
     @State private var hostingIssueMessage: String?
     @State private var isConnecting = false
     @State private var youtubeIssueMessage: String?

     @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                ForEach(SocialPlatform.allCases, id: \.self) { platform in
                    platformCredentialSection(for: platform)
                 }
              }
              .sheet(item: $helpPlatform) { platform in
                PlatformHelpView(platform: platform)
               }
              .navigationTitle(AppStrings.Settings.navigationTitle)
              .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.Settings.cancelButton, systemImage: "xmark") {
                        dismiss()
                       }
                   // Audit A12: Esc cancels.
                   .keyboardShortcut(.cancelAction)
                     }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.Settings.saveButton, systemImage: "checkmark") {
                        handleSave()
                       }
                   // Audit A12: ⌘S saves credentials. (.defaultAction also floated in
                   // the audit; ⌘S wins — one unambiguous shortcut per button in a
                   // form full of text fields.)
                   .keyboardShortcut("s", modifiers: .command)
                     }
                  }
                  .alert(
                    AppStrings.Settings.hostingIssueTitle,
                    isPresented: Binding(
                        get: { hostingIssueMessage != nil },
                        set: { if !$0 { hostingIssueMessage = nil } }
                    ),
                    presenting: hostingIssueMessage
                  ) { _ in
                    Button(AppStrings.Settings.cancelButton, role: .cancel) { }
                  } message: { message in
                    Text(message)
                  }
                  .alert(
                    AppStrings.Settings.googleSignInTitle,
                    isPresented: Binding(
                        get: { youtubeIssueMessage != nil },
                        set: { if !$0 { youtubeIssueMessage = nil } }
                    ),
                    presenting: youtubeIssueMessage
                  ) { _ in
                    Button(AppStrings.Settings.cancelButton, role: .cancel) { }
                  } message: { message in
                    Text(message)
                  }
                  .task {
                    loadCredentials()
                  }
              }
          }

     // MARK: - Per-platform credential sections

    @ViewBuilder
    private func platformCredentialSection(for platform: SocialPlatform) -> some View {
        switch platform {
        case .youTube:
            Section {
                TextField(AppStrings.Settings.youtubeClientId, text: extraFieldBinding(for: platform, key: "oauthClientId"))
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .accessibilityLabel(AppStrings.Settings.youtubeClientId)
                HStack {
                    Text(isYouTubeConnected ? AppStrings.Settings.youtubeConnected : AppStrings.Settings.youtubeNotConnected)
                        .font(.caption)
                        .foregroundStyle(isYouTubeConnected ? Color.green : Color.secondary)
                    Spacer()
                    if isConnecting {
                        ProgressView()
                    } else {
                        Button(isYouTubeConnected ? AppStrings.Settings.youtubeReconnectButton : AppStrings.Settings.youtubeConnectButton) {
                            Task { await connectYouTube() }
                        }
                        .disabled(isConnecting)
                    }
                }
                  } header: {
                sectionHeader(title: "YouTube", for: platform)
               }

        case .facebook:
            Section {
                SecureField(AppStrings.Settings.pageAccessToken, text: accessTokenBinding(for: platform))
                    .accessibilityLabel(AppStrings.Settings.pageAccessToken)
                  } header: {
                sectionHeader(title: "Facebook", for: platform)
               }

        case .instagram:
            Section {
                TextField(AppStrings.Settings.appID, text: apiKeyBinding(for: platform))
                    .accessibilityLabel(AppStrings.Settings.appID)
                SecureField(AppStrings.Settings.clientToken, text: extraFieldBinding(for: platform, key: "clientToken"))
                    .accessibilityLabel(AppStrings.Settings.clientToken)
                SecureField(AppStrings.Settings.userAccessToken, text: accessTokenBinding(for: platform))
                    .accessibilityLabel(AppStrings.Settings.userAccessToken)
                  } header: {
                sectionHeader(title: "Instagram", for: platform)
               }
            Section {
                TextField(AppStrings.Settings.s3Endpoint, text: extraFieldBinding(for: platform, key: "s3ApiEndpoint"))
                    .accessibilityLabel(AppStrings.Settings.s3Endpoint)
                TextField(AppStrings.Settings.s3Region, text: extraFieldBinding(for: platform, key: "s3Region"))
                    .accessibilityLabel(AppStrings.Settings.s3Region)
                TextField(AppStrings.Settings.s3Bucket, text: extraFieldBinding(for: platform, key: "s3Bucket"))
                    .accessibilityLabel(AppStrings.Settings.s3Bucket)
                SecureField(AppStrings.Settings.s3AccessKey, text: extraFieldBinding(for: platform, key: "s3AccessKeyId"))
                    .accessibilityLabel(AppStrings.Settings.s3AccessKey)
                SecureField(AppStrings.Settings.s3SecretKey, text: extraFieldBinding(for: platform, key: "s3SecretAccessKey"))
                    .accessibilityLabel(AppStrings.Settings.s3SecretKey)
                TextField(AppStrings.Settings.s3PublicBase, text: extraFieldBinding(for: platform, key: "s3PublicUrlBase"))
                    .accessibilityLabel(AppStrings.Settings.s3PublicBase)
                  } header: {
                // Audit A15: the hosting caption is this section's semantic header
                // now — grouping instead of mid-section body text.
                Text(AppStrings.Settings.mediaHostingHeader)
                    .font(.caption)
                    .foregroundStyle(.secondary)
               }

        case .telegram:
            Section {
                SecureField(AppStrings.Settings.botToken, text: apiKeyBinding(for: platform))
                    .accessibilityLabel(AppStrings.Settings.botToken)
                TextField(AppStrings.Settings.chatID, text: chatIdBinding(for: platform))
                    .accessibilityLabel(AppStrings.Settings.chatID)
                  } header: {
                sectionHeader(title: "Telegram", for: platform)
               }

        case .tikTok:
            Section {
                SecureField(AppStrings.Settings.clientKey, text: apiKeyBinding(for: platform))
                    .accessibilityLabel(AppStrings.Settings.clientKey)
                SecureField(AppStrings.Settings.clientSecret, text: extraFieldBinding(for: platform, key: "clientSecret"))
                    .accessibilityLabel(AppStrings.Settings.clientSecret)
                SecureField(AppStrings.Settings.accessToken, text: accessTokenBinding(for: platform))
                    .accessibilityLabel(AppStrings.Settings.accessToken)
                  } header: {
                sectionHeader(title: "TikTok", for: platform)
               }

        case .x:
            Section {
                SecureField(AppStrings.Settings.apiKey, text: apiKeyBinding(for: platform))
                    .accessibilityLabel(AppStrings.Settings.apiKey)
                SecureField(AppStrings.Settings.apiKeySecret, text: extraFieldBinding(for: platform, key: "apiSecret"))
                    .accessibilityLabel(AppStrings.Settings.apiKeySecret)
                SecureField(AppStrings.Settings.accessToken, text: accessTokenBinding(for: platform))
                    .accessibilityLabel(AppStrings.Settings.accessToken)
                SecureField(AppStrings.Settings.accessTokenSecret, text: extraFieldBinding(for: platform, key: "accessSecret"))
                    .accessibilityLabel(AppStrings.Settings.accessTokenSecret)
                  } header: {
                sectionHeader(title: "X (Twitter)", for: platform)
               }
          }
       }

     // MARK: - Section header with setup help

    private func sectionHeader(title: String, for platform: SocialPlatform) -> some View {
        HStack {
            Text(title)
            Spacer()
            Button {
                helpPlatform = platform
             } label: {
                Image(systemName: "questionmark.circle")
                     .imageScale(.medium)
             }
             .buttonStyle(.plain)
             .foregroundStyle(.secondary)
             // Audit A8: 44×44pt minimum target (was ~16pt).
             .frame(minWidth: 44, minHeight: 44)
             .contentShape(Rectangle())
             .accessibilityLabel(AppStrings.Settings.helpButtonLabel)
         }
    }

     // MARK: - Helper bindings

    private func apiKeyBinding(for platform: SocialPlatform) -> Binding<String> {
         .init(
            get: { credentials[platform, default: .init(apiKey: "")].apiKey },
            set: {
                var cred = credentials[platform, default: .init(apiKey: "")]
                cred.apiKey = $0
                credentials[platform] = cred
              }
          )
       }

    private func accessTokenBinding(for platform: SocialPlatform) -> Binding<String> {
         .init(
            get: { credentials[platform, default: .init(apiKey: "")].accessToken },
            set: {
                var cred = credentials[platform, default: .init(apiKey: "")]
                cred.accessToken = $0
                credentials[platform] = cred
              }
          )
       }

    private func extraFieldBinding(for platform: SocialPlatform, key: String) -> Binding<String> {
         .init(
            get: { credentials[platform, default: .init(apiKey: "")].extra?[key] ?? "" },
            set: {
                var cred = credentials[platform, default: .init(apiKey: "")]
                if cred.extra == nil { cred.extra = [:] }
                cred.extra?[key] = $0
                credentials[platform] = cred
              }
          )
       }

    private func chatIdBinding(for platform: SocialPlatform) -> Binding<String> {
        extraFieldBinding(for: platform, key: "chatId")
       }

     // MARK: - Load / Save

    private func loadCredentials() {
        for platform in SocialPlatform.allCases {
            if let data = KeychainHelper.load(key: platform.keychainKey),
               let credential = PlatformCredential.decode(from: data) {
                credentials[platform] = credential
              }
           }
        }

    private func handleSave() {
        let instagramCredential = credentials[.instagram] ?? PlatformCredential(apiKey: "")
        switch InstagramHostingConfig.validate(instagramCredential) {
        case .incompleteFields:
            hostingIssueMessage = AppStrings.Settings.hostingIssueIncomplete
            return
        case .templateMissingKeyPlaceholder:
            hostingIssueMessage = AppStrings.Settings.hostingIssueTemplate
            return
        case .insecureURL:
            hostingIssueMessage = AppStrings.Settings.hostingIssueInsecure
            return
        case .none:
            break
        }
        saveCredentials()
        dismiss()
    }

    private var isYouTubeConnected: Bool {
        let credential = credentials[.youTube] ?? PlatformCredential(apiKey: "")
        return !credential.accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !credential.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @MainActor
    private func connectYouTube() async {
        isConnecting = true
        defer { isConnecting = false }
        let clientID = (credentials[.youTube]?.extra?["oauthClientId"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            youtubeIssueMessage = AppStrings.Settings.youtubeClientIdMissing
            return
        }
        guard GoogleOAuthCoordinator.reverseClientIDScheme(clientID: clientID) != nil else {
            youtubeIssueMessage = AppStrings.Settings.youtubeClientIdInvalid
            return
        }
        do {
            let bundle = try await GoogleOAuthCoordinator().connect(clientID: clientID)
            var credential = credentials[.youTube] ?? PlatformCredential(apiKey: "")
            credential.accessToken = bundle.accessToken
            credential.refreshToken = bundle.refreshToken
            credential.expiresAt = bundle.expiresAt
            credentials[.youTube] = credential
            saveCredentials()
        } catch {
            youtubeIssueMessage = error.localizedDescription
        }
    }

    private func saveCredentials() {
        for (platform, credential) in credentials {
            if let data = credential.encodeToKeychainData() {
                let status = KeychainHelper.save(key: platform.keychainKey, data: data)
                if status != noErr {
                    _settingsLogger.error("Error saving credentials for \(platform.rawValue): \(status)")
                   }
                }
            }
        }
}

#Preview {
    SettingsView()
}
