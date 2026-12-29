import Foundation

enum FunctionKeyDisplayMode: CaseIterable, Equatable {
    case left
    case right
    case last
    case both

    init?(persistedValue: String) {
        switch persistedValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "left", "left cmd":
            self = .left
        case "right", "right text":
            self = .right
        case "last", "last txt", "last text":
            self = .last
        case "both", "both text", "both texts":
            self = .both
        default:
            return nil
        }
    }

    func next(hasThreeFormEntries: Bool = true) -> Self {
        guard hasThreeFormEntries else {
            switch self {
            case .left:
                return .right
            case .right:
                return .last
            case .last, .both:
                return .left
            }
        }

        switch self {
        case .left:
            return .right
        case .right:
            return .last
        case .last:
            return .left
        case .both:
            return .left
        }
    }

    var persistedValue: String {
        switch self {
        case .left:
            return "left cmd"
        case .right:
            return "right text"
        case .last:
            return "last text"
        case .both:
            return "both texts"
        }
    }

    var title: String {
        switch self {
        case .left:
            return "Command"
        case .right:
            return "Button"
        case .last:
            return "Btn Text"
        case .both:
            return "All"
        }
    }

    func title(hasThreeFormEntries: Bool) -> String {
        guard hasThreeFormEntries else {
            switch self {
            case .left:
                return "Command"
            case .right:
                return "Button"
            case .last:
                return "Button Text"
            case .both:
                return "Button"
            }
        }

        switch self {
        case .left:
            return "Command"
        case .right:
            return "Button first"
        case .last:
            return "Button second"
        case .both:
            return "Button"
        }
    }

    func normalized(hasThreeFormEntries: Bool) -> Self {
        if hasThreeFormEntries {
            return self == .both ? .right : self
        }

        switch self {
        case .left, .right:
            return self
        case .last:
            return .last
        case .both:
            return .right
        }
    }
}
