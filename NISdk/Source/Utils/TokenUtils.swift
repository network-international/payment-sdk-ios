//
//  TokenUtils.swift
//  NISdk
//
//  Created by Johnny Peter on 28/08/19.
//  Copyright © 2019 Network International. All rights reserved.
//

import Foundation

class TokenUtils {
    /// Returns nil when any required token is absent or has no value, so callers can fail explicitly.
    static func extractTokens(headerValue: String, tokenPatterns: [String]) -> [String:String]? {
        let tokens: [String] = headerValue.components(separatedBy: ",") // Get the two top level token strings
        var tokenSubComponents: [String] = []
        for tokenComponent in tokens { // Get all substrings within a token field
            tokenSubComponents.append(contentsOf: tokenComponent.components(separatedBy: ";"))
        }
        var requiredTokens: [String:String] = [:]
        for tokenPattern in tokenPatterns {
            guard let tokenField = tokenSubComponents.first(where: { $0.contains(tokenPattern) }) else {
                return nil
            }
            let parts = tokenField.components(separatedBy: "\(tokenPattern)=")
            guard parts.count >= 2, !parts[1].isEmpty else {
                return nil
            }
            requiredTokens[tokenPattern] = parts[1]
        }
        return requiredTokens
    }
}
