import Testing
import UIKit

@testable import SENSTA

struct SenstaThemeTests {
  @Test func sharedExhibitPaletteResolvesForLightAndDarkMode() {
    #expect(hex(SenstaTheme.backgroundUIColor, style: .light) == 0xCCCCCC)
    #expect(hex(SenstaTheme.backgroundUIColor, style: .dark) == 0x303030)
    #expect(hex(SenstaTheme.surfaceUIColor, style: .light) == 0xF7F7F7)
    #expect(hex(SenstaTheme.surfaceUIColor, style: .dark) == 0x454545)
    #expect(hex(SenstaTheme.primaryUIColor, style: .light) == 0x262626)
    #expect(hex(SenstaTheme.primaryUIColor, style: .dark) == 0xEDEDED)
    #expect(hex(SenstaTheme.containerUIColor, style: .light) == 0xDADADA)
    #expect(hex(SenstaTheme.containerUIColor, style: .dark) == 0x3B3B3B)
  }

  @Test func displayFontIsBundled() {
    #expect(UIFont(name: SenstaTheme.displayFontName, size: 20) != nil)
  }

  private func hex(_ color: UIColor, style: UIUserInterfaceStyle) -> UInt32 {
    let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 0
    resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    return UInt32((red * 255).rounded()) << 16
      | UInt32((green * 255).rounded()) << 8
      | UInt32((blue * 255).rounded())
  }
}
