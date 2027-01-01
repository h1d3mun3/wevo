//
//  ProposeServerStatus.swift
//  Wevo
//
//  Created on 3/11/26.
//

import SwiftUI

enum ProposeServerStatus: Equatable {
    case unknown
    case checking
    case exists
    case notFound
    case localOnly
    /// Every server answered, and none supports the kind of key that the propose uses.
    case notSupported
    case error(String)

    /// Whether sending the propose to a server makes sense.
    var canResend: Bool {
        switch self {
        case .exists, .localOnly, .notSupported: false
        case .unknown, .checking, .notFound, .error: true
        }
    }

    var icon: String {
        switch self {
        case .unknown: return "circle"
        case .checking: return "circle.dotted"
        case .exists: return "checkmark.circle.fill"
        case .notFound: return "xmark.circle"
        case .localOnly, .notSupported: return "iphone"
        case .error: return "exclamationmark.triangle"
        }
    }

    var color: Color {
        switch self {
        case .unknown: return .gray
        case .checking: return .blue
        case .exists: return .green
        case .notFound: return .orange
        case .localOnly: return .secondary
        case .notSupported: return .orange
        case .error: return .red
        }
    }

    var description: String {
        switch self {
        case .unknown: return "Unknown"
        case .checking: return "Checking..."
        case .exists: return "On server"
        case .notFound: return "Not on server"
        case .localOnly: return "Local only"
        case .notSupported: return "On this device only: no server supports this kind of key"
        case .error(let message): return "Error: \(message)"
        }
    }
}
