//
//  AvailabilityStatus+Colors.swift
//  UFree
//
//  Created by Khang Vu on 01/01/26.
//

import SwiftUI

extension AvailabilityStatus {
    /// Returns the display color for this availability status
    var displayColor: Color {
        switch self {
        case .free:
            return Color("StatusFree")
        case .busy:
            return Color("StatusBusy")
        case .morningOnly:
            return Color("StatusMorning")
        case .afternoonOnly:
            return Color("StatusAfternoon")
        case .eveningOnly:
            return Color("StatusEvening")
        case .unknown:
            return Color("StatusUnknown")
        case .mixed:
            // For mixed days, we use the free color (green) because it indicates 
            // there is at least some availability.
            return Color("StatusFree")
        }
    }

    /// Drawn next to the colour so status stays clear with Differentiate Without Colour.
    var statusSymbol: String {
        switch self {
        case .free, .mixed: return "checkmark"
        case .busy: return "cup.and.saucer.fill"
        case .morningOnly: return "sunrise.fill"
        case .afternoonOnly: return "sun.max.fill"
        case .eveningOnly: return "moon.fill"
        case .unknown: return "questionmark"
        }
    }
}
