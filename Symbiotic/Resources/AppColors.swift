import SwiftUI

struct AppColors {
    static let pastelPink = Color(hex: "FFB7B2")
    static let pastelOrange = Color(hex: "FFDAC1")
    static let pastelYellow = Color(hex: "FFF9C4")
    static let pastelGreen = Color(hex: "E2F0CB")
    static let pastelBlue = Color(hex: "B2E2F2")
    static let pastelLavender = Color(hex: "E6E6FA")
    
    static let rainbowGradient = LinearGradient(
        colors: [pastelPink, pastelOrange, pastelYellow, pastelGreen, pastelBlue, pastelLavender],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
