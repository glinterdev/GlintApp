import Foundation

/// A short message shown over the app, used for import results and errors.
struct Toast: Identifiable, Equatable {
    enum Kind: Equatable {
        case success
        case info
        case error

        var symbol: String {
            switch self {
            case .success: return "checkmark.circle.fill"
            case .info: return "info.circle.fill"
            case .error: return "exclamationmark.triangle.fill"
            }
        }
    }

    var id: UUID = UUID()
    var kind: Kind
    var title: String
    var message: String?
}
