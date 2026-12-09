//
//  PublishingService.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-21.
//

import Foundation

protocol PublishingService: Sendable {
    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult

    /// Option kinds this publisher honors; drives which compose panel rows appear.
    var supportedOptions: [PlatformOptionKind] { get }
}

extension PublishingService {
    var supportedOptions: [PlatformOptionKind] { [] }
}
