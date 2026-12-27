import Vim

/// The menu-bar icon: the only mode display where uvim draws no block cursor.
enum MenuBarIcon {
    case off, permissionMissing, idle, insert, normal, visual, replace, navigation

    init(navigating: Bool, vimEnabled: Bool, permitted: Bool, secureInput: Bool, mode: VimState.Mode?) {
        if navigating {
            self = .navigation
        } else if !vimEnabled {
            self = .off
        } else if !permitted {
            self = .permissionMissing
        } else {
            switch secureInput ? nil : mode {
            case nil: self = .idle
            case .insert?: self = .insert
            case .normal?: self = .normal
            case .visual?: self = .visual
            case .replace?: self = .replace
            }
        }
    }

    /// Outlined where keys type, filled where they are commands.
    var symbolName: String {
        switch self {
        case .off: return "square.slash"
        case .permissionMissing: return "exclamationmark.square"
        case .idle: return "square.dashed"
        case .insert: return "i.square"
        case .normal: return "n.square.fill"
        case .visual: return "v.square.fill"
        case .replace: return "r.square"
        case .navigation: return "arrow.up.and.down.square.fill"
        }
    }
}
