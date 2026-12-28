import SwiftUI

/// 댓글 본문에 붙은 이모티콘. html은 댓글을 고칠 때 그대로 되돌려 보낸다.
struct CommentSticker: Equatable, Sendable {
  let html: String
  let url: URL
  let description: String

  /// 이모티콘 그림은 이 서버의 것만 불러온다.
  private static let origin = "https://sensta.me"
  private static let pattern = #"(?i)<img\b[^>]*\bnubo-sticker\b[^>]*>"#

  /// 본문에서 이모티콘을 떼어 낸다. 다른 서버의 그림은 버린다.
  static func split(_ content: String) -> (body: String, stickers: [CommentSticker]) {
    var stickers: [CommentSticker] = []
    var rest = content[...]
    while let range = rest.range(of: pattern, options: .regularExpression) {
      if let sticker = CommentSticker(tag: String(rest[range])) { stickers.append(sticker) }
      rest = rest[range.upperBound...]
    }
    return (
      content.replacingOccurrences(of: pattern, with: "", options: .regularExpression), stickers
    )
  }

  private init?(tag: String) {
    guard var path = ArticleParser.attribute("src", in: tag) else { return nil }
    if path.hasPrefix(Self.origin + "/") { path.removeFirst(Self.origin.count) }
    guard path.hasPrefix("/"), !path.hasPrefix("//"), let url = URL(string: Self.origin + path)
    else { return nil }
    html = tag
    self.url = url
    description = ArticleParser.attribute("alt", in: tag) ?? "이모티콘"
  }
}

struct CommentStickerImage: View {
  let sticker: CommentSticker
  private static let size: CGFloat = 96

  var body: some View {
    CachedAsyncPhotoImage(
      url: sticker.url, targetSize: CGSize(width: Self.size, height: Self.size)
    ) { phase in
      switch phase {
      case .success(let image):
        image.resizable().scaledToFit()
      case .failure:
        // 그림을 읽지 못해도 빈 댓글로 보이지 않게 설명을 남긴다.
        Text(sticker.description).font(.caption).foregroundStyle(SenstaTheme.secondary)
      default:
        Color.clear
      }
    }
    .frame(width: Self.size, height: Self.size)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(sticker.description)
    .accessibilityAddTraits(.isImage)
  }
}
