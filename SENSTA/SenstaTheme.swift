import SwiftUI
import UIKit

/// sensta.me의 전시 스킨과 같은 무채색 벽이다. 사진의 색을 왜곡하지 않도록 유채색은 리액션과
/// 새 알림을 뜻하는 dot, 그리고 오류에만 쓴다.
enum SenstaTheme {
  static let cornerRadius: CGFloat = 4

  /// 제목용 명조 Hahmlet Medium. 파일 안의 PostScript 이름은 Hahmlet-Regular로 적혀 있다.
  static let displayFontName = "Hahmlet-Regular"

  static func display(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
    .custom(displayFontName, size: size, relativeTo: style)
  }

  static let backgroundUIColor = dynamic(light: 0xCCCCCC, dark: 0x303030)
  static let surfaceUIColor = dynamic(light: 0xF7F7F7, dark: 0x454545)
  static let surfaceLowUIColor = dynamic(light: 0xF2F2F2, dark: 0x3F3F3F)
  static let containerUIColor = dynamic(light: 0xDADADA, dark: 0x3B3B3B)
  static let containerHighUIColor = dynamic(light: 0xF2F2F2, dark: 0x3F3F3F)
  static let containerHighestUIColor = dynamic(light: 0xC2C2C2, dark: 0x484848)
  static let foregroundUIColor = dynamic(light: 0x1F1F1F, dark: 0xEDEDED)
  static let secondaryUIColor = dynamic(light: 0x474747, dark: 0xBABABA)
  static let outlineUIColor = dynamic(light: 0x7A7A7A, dark: 0x8A8A8A)
  static let outlineVariantUIColor = dynamic(light: 0xADADAD, dark: 0x545454)
  static let primaryUIColor = dynamic(light: 0x262626, dark: 0xEDEDED)
  static let onPrimaryUIColor = dynamic(light: 0xF5F5F5, dark: 0x262626)
  static let primaryContainerUIColor = dynamic(light: 0xBEBEBE, dark: 0x4B4B4B)
  static let onPrimaryContainerUIColor = dynamic(light: 0x1F1F1F, dark: 0xEDEDED)
  static let errorUIColor = dynamic(light: 0xA3121F, dark: 0xFFB4AB)
  static let dotUIColor = dynamic(light: 0xC8102E, dark: 0xEC4A5F)

  static let background = Color(uiColor: backgroundUIColor)
  static let surface = Color(uiColor: surfaceUIColor)
  static let surfaceLow = Color(uiColor: surfaceLowUIColor)
  static let container = Color(uiColor: containerUIColor)
  static let containerHigh = Color(uiColor: containerHighUIColor)
  static let containerHighest = Color(uiColor: containerHighestUIColor)
  static let foreground = Color(uiColor: foregroundUIColor)
  static let secondary = Color(uiColor: secondaryUIColor)
  static let outline = Color(uiColor: outlineUIColor)
  static let outlineVariant = Color(uiColor: outlineVariantUIColor)
  static let primary = Color(uiColor: primaryUIColor)
  static let onPrimary = Color(uiColor: onPrimaryUIColor)
  static let primaryContainer = Color(uiColor: primaryContainerUIColor)
  static let onPrimaryContainer = Color(uiColor: onPrimaryContainerUIColor)
  static let error = Color(uiColor: errorUIColor)
  static let dot = Color(uiColor: dotUIColor)

  private static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
    UIColor { traits in color(traits.userInterfaceStyle == .dark ? dark : light) }
  }

  private static func color(_ rgb: UInt32) -> UIColor {
    UIColor(
      red: CGFloat((rgb >> 16) & 0xFF) / 255,
      green: CGFloat((rgb >> 8) & 0xFF) / 255,
      blue: CGFloat(rgb & 0xFF) / 255,
      alpha: 1)
  }
}

private struct SenstaScreenStyle: ViewModifier {
  func body(content: Content) -> some View {
    content
      .scrollContentBackground(.hidden)
      .background(SenstaTheme.background.ignoresSafeArea())
      // .secondary는 기본색에 투명도를 준 값이라 회색 벽에서 흐리다. 보조 글자는 SenstaTheme.secondary를 쓴다.
      .foregroundStyle(SenstaTheme.foreground)
      .tint(SenstaTheme.primary)
      .toolbarBackground(SenstaTheme.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
  }
}

extension View {
  func senstaScreenStyle() -> some View {
    modifier(SenstaScreenStyle())
  }
}

/// 어두운 화면에서 밝은 primary 위에 흰 글자가 놓이지 않도록 글자색을 함께 정하는 강조 버튼.
struct SenstaProminentButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.controlSize) private var controlSize

  func makeBody(configuration: Configuration) -> some View {
    let isSmall = controlSize == .small || controlSize == .mini
    configuration.label
      .font(isSmall ? .subheadline.weight(.semibold) : .body.weight(.semibold))
      .foregroundStyle(SenstaTheme.onPrimary)
      .padding(.horizontal, isSmall ? 12 : 16)
      .padding(.vertical, isSmall ? 7 : 6)
      .frame(minHeight: isSmall ? 32 : 44)
      .background(SenstaTheme.primary, in: RoundedRectangle(cornerRadius: 6))
      .contentShape(Rectangle())
      .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
  }
}

extension ButtonStyle where Self == SenstaProminentButtonStyle {
  static var senstaProminent: SenstaProminentButtonStyle { SenstaProminentButtonStyle() }
}
