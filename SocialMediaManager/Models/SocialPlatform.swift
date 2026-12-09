//
//  SocialPlatform.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-20.
//

import Foundation

public enum SocialPlatform: String, CaseIterable, Identifiable, Sendable {
    case youTube = "YouTube"
    case facebook = "Facebook"
    case instagram = "Instagram"
    case telegram = "Telegram"
    case x = "X"
    case tikTok = "TikTok"

    public var id: String { self.rawValue }

    var keychainKey: String {
         "apiKey_\(self.rawValue)"
      }

    var characterLimit: Int {
        switch self {
        case .x: return 4000
        case .instagram: return 2200
        case .facebook: return 63206
        case .telegram: return 0     // No hard limit
        case .youTube: return 5000    // Description limit
        case .tikTok: return 300
          }
      }

    var icon: String {
        switch self {
        case .facebook: return "facebook"
        case .instagram: return "instagram"
        case .x: return "x.circle"
        case .youTube: return "youtube"
        case .tikTok: return "tiktok"
        case .telegram: return "paperplane"
          }
      }

    // MARK: - Configuration

    /// A credential value a platform requires before it can be used for publishing.
    enum RequiredCredential: Sendable {
        case apiKey
        case accessToken
        case extra(String)
    }

    /// The credential fields this platform needs, matching what its publisher validates.
    var requiredCredentials: [RequiredCredential] {
        switch self {
        case .youTube: return [.extra("oauthClientId"), .accessToken]
        case .facebook: return [.accessToken]
        case .instagram: return [.apiKey, .accessToken]
        case .telegram: return [.apiKey, .extra("chatId")]
        case .x: return [.apiKey, .accessToken, .extra("apiSecret"), .extra("accessSecret")]
        case .tikTok: return [.apiKey, .accessToken, .extra("clientSecret")]
        }
    }

    /// Returns `true` when every credential this platform requires is present and non-empty.
    func isConfigured(with credential: PlatformCredential) -> Bool {
        requiredCredentials.allSatisfy { field in
            let value: String
            switch field {
            case .apiKey:
                value = credential.apiKey
            case .accessToken:
                value = credential.accessToken
            case .extra(let key):
                value = credential.extra?[key] ?? ""
            }
            return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Platforms whose credentials are fully configured, in `allCases` order.
    static func configuredPlatforms(
        credentialDataLoader: (String) -> Data? = { KeychainHelper.load(key: $0) }
    ) -> [SocialPlatform] {
        allCases.filter { platform in
            guard let data = credentialDataLoader(platform.keychainKey),
                  let credential = PlatformCredential.decode(from: data) else {
                return false
            }
            return platform.isConfigured(with: credential)
        }
    }

    // MARK: - Publish capabilities

    var publishCapabilities: PlatformPublishCapabilities {
        switch self {
        case .youTube:
            // True hard ceilings (YouTube Help 71673, verified 2026-12-08): "256 GB or
            // 12 hours, whichever is less." The 15-minute unverified cap is account state,
            // not platform state — encoding it would falsely block verified accounts, so
            // the profile carries the absolute maxima only. Shorts (≤180 s) is a
            // discoverability category, not a limit.
            return PlatformPublishCapabilities(
                formats: [], defaultFormat: nil,
                visibilities: [.publicVisibility, .unlisted, .privateVisibility],
                defaultVisibility: .publicVisibility,
                formatLimits: [:],
                maxVideoSeconds: 43200, maxMediaBytes: 256 * 1024 * 1024 * 1024)
        case .facebook:
            // VERIFY 2026-12-06: Reel caps unverified; format choice needs rework against
            // current Graph API (see spec open items).
            // No `.visibility`: Page posts have no documented API audience setting
            // (spec decision 12, 2026-12-06). Do not add one without Meta docs to back it.
            return PlatformPublishCapabilities(
                formats: [.reel, .video], defaultFormat: .video,
                visibilities: [], defaultVisibility: nil,
                formatLimits: [.reel: FormatLimit(maxSeconds: 900, requiresVerticalOrSquare: true)],
                maxVideoSeconds: nil, maxMediaBytes: nil)
        case .instagram:
            // VERIFY 2026-12-06: Story/feed caps and whether the current Instagram Login API
            // still exposes a format choice (spec open items).
            return PlatformPublishCapabilities(
                formats: [.reel, .story, .feedVideo], defaultFormat: .reel,
                visibilities: [], defaultVisibility: nil,
                formatLimits: [
                    .story: FormatLimit(maxSeconds: 60, requiresVerticalOrSquare: true),
                    .reel: FormatLimit(maxSeconds: 900, requiresVerticalOrSquare: true, requiresVideo: true),
                    .feedVideo: FormatLimit(maxSeconds: 900, requiresVerticalOrSquare: false),
                ],
                maxVideoSeconds: nil, maxMediaBytes: nil)
        case .telegram:
            return PlatformPublishCapabilities(
                formats: [], defaultFormat: nil,
                visibilities: [], defaultVisibility: nil,
                formatLimits: [:],
                maxVideoSeconds: nil, maxMediaBytes: 50 * 1024 * 1024)
        case .x:
            return PlatformPublishCapabilities(
                formats: [], defaultFormat: nil,
                visibilities: [], defaultVisibility: nil,
                formatLimits: [:],
                maxVideoSeconds: nil, maxMediaBytes: nil)
        case .tikTok:
            return PlatformPublishCapabilities(
                formats: [], defaultFormat: nil,
                visibilities: [.publicVisibility, .friends, .privateVisibility],
                defaultVisibility: .publicVisibility,
                formatLimits: [:],
                maxVideoSeconds: 600, maxMediaBytes: nil)
        }
    }

    /// Platform-level media incompatibilities, independent of any chosen publish option.
    func mediaIssues(videoDurationSeconds: Double?, actualBytes: Int?) -> [MediaIssue] {
        var issues: [MediaIssue] = []
        if let limit = publishCapabilities.maxVideoSeconds,
           let seconds = videoDurationSeconds, seconds > limit {
            issues.append(.videoTooLong(limitSeconds: limit, actualSeconds: seconds))
        }
        if let limit = publishCapabilities.maxMediaBytes,
           let bytes = actualBytes, bytes > limit {
            issues.append(.mediaTooLarge(limitBytes: limit, actualBytes: bytes))
        }
        return issues
    }

    /// Checks a user selection against the platform's format limits for the attached media.
    func validate(selection: PlatformPublishSelection, mediaFacts: MediaFacts?) -> [SelectionValidationIssue] {
        guard let format = selection.format,
              let limit = publishCapabilities.formatLimits[format] else { return [] }
        var issues: [SelectionValidationIssue] = []
        if let maxSeconds = limit.maxSeconds,
           let facts = mediaFacts, facts.durationSeconds > maxSeconds {
            issues.append(.formatTooLong(limitSeconds: maxSeconds, actualSeconds: facts.durationSeconds))
        }
        if limit.requiresVerticalOrSquare,
           let facts = mediaFacts, !facts.isVerticalOrSquare {
            issues.append(.formatAspectMismatch(requiresVertical: true))
        }
        if limit.requiresVideo, mediaFacts == nil {
            issues.append(.formatRequiresVideo)
        }
        return issues
    }
}

enum SelectionValidationIssue: Equatable, Sendable {
    case formatTooLong(limitSeconds: Double, actualSeconds: Double)
    case formatAspectMismatch(requiresVertical: Bool)
    case formatRequiresVideo
}

/// A kind of per-platform publish option a publisher may support.
enum PlatformOptionKind: Sendable, Equatable {
    case format
    case visibility
}

// MARK: - Publish capabilities value types (file scope)

enum PublishFormat: String, Codable, CaseIterable, Sendable {
    case reel, story, feedVideo, video
}

enum Visibility: String, Codable, CaseIterable, Sendable {
    case publicVisibility = "public"
    case friends
    case privateVisibility = "private"
    case unlisted
}

struct FormatLimit: Equatable, Sendable {
    var maxSeconds: Double?
    var requiresVerticalOrSquare: Bool
    var requiresVideo: Bool = false
}

struct PlatformPublishCapabilities: Sendable {
    var formats: [PublishFormat]
    var defaultFormat: PublishFormat?
    var visibilities: [Visibility]
    var defaultVisibility: Visibility?
    var formatLimits: [PublishFormat: FormatLimit]
    /// Platform-level hard caps that apply regardless of chosen format.
    var maxVideoSeconds: Double?
    var maxMediaBytes: Int?
}

enum MediaIssue: Equatable, Sendable {
    case videoTooLong(limitSeconds: Double, actualSeconds: Double)
    case mediaTooLarge(limitBytes: Int, actualBytes: Int)
}
