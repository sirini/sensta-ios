import SwiftUI

/// 소식 본문을 이루는 문단 단위 블록. 문자열에는 링크와 강조 같은 인라인 태그만 남는다.
enum ArticleBlock: Equatable {
  case heading(String)
  case paragraph(String)
  case quote(String)
  case listItem(String, number: Int?)
  case image(source: String, description: String)
  case divider
}

enum ArticleParser {
  private static let blockTag = expression(
    #"<(/?)(p|div|h[1-6]|ul|ol|li|hr|blockquote|pre|figure|figcaption|table|tr|td|th|img)\b([^>]*)>"#
  )
  private static let anyTag = expression(#"<(/?)([a-z][a-z0-9]*)\b([^>]*)>"#)
  private static let edgeBreak = #"(?i)^(?:\s|&nbsp;|<br\s*/?>)+|(?:\s|&nbsp;|<br\s*/?>)+$"#

  private static func expression(_ pattern: String) -> NSRegularExpression {
    try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
  }

  /// GOAPI가 정화해 내려준 본문 HTML을 화면에 그릴 블록으로 나눈다. 빈 문단은 버린다.
  static func blocks(from html: String) -> [ArticleBlock] {
    let source = html as NSString
    var blocks: [ArticleBlock] = []
    var lists: [Int?] = []
    var inline = ""
    var kind = "p"
    var quoteDepth = 0

    func flush() {
      let content = inline.replacingOccurrences(
        of: edgeBreak, with: "", options: .regularExpression)
      inline = ""
      guard !content.nuboSingleLineText.isEmpty else { return }
      if kind.hasPrefix("h") {
        blocks.append(.heading(content))
      } else if kind == "li" {
        let number = (lists.last ?? nil).map { $0 + 1 }
        if let number { lists[lists.count - 1] = number }
        blocks.append(.listItem(content, number: number))
        // 한 항목 안에 문단이 여러 개여도 번호는 한 번만 붙인다.
        kind = "p"
      } else if quoteDepth > 0 {
        blocks.append(.quote(content))
      } else {
        blocks.append(.paragraph(content))
      }
    }

    var position = 0
    for match in blockTag.matches(in: html, range: NSRange(location: 0, length: source.length)) {
      inline += source.substring(
        with: NSRange(location: position, length: match.range.location - position))
      position = NSMaxRange(match.range)
      let closing = match.range(at: 1).length > 0
      let tag = source.substring(with: match.range(at: 2)).lowercased()
      let attributes = source.substring(with: match.range(at: 3))

      // <li><p>처럼 감싼 문단은 항목의 내용이므로 아직 끊지 않는다.
      if !closing, kind == "li", tag == "p" || tag == "div",
        inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        continue
      }
      flush()
      switch tag {
      case "hr": blocks.append(.divider)
      case "img":
        if let src = attribute("src", in: attributes) {
          blocks.append(.image(source: src, description: attribute("alt", in: attributes) ?? ""))
        }
      case "ul", "ol":
        if closing { _ = lists.popLast() } else { lists.append(tag == "ol" ? 0 : nil) }
      case "blockquote": quoteDepth = max(0, quoteDepth + (closing ? -1 : 1))
      default: break
      }
      let startsBlock = tag == "li" || (tag.hasPrefix("h") && tag != "hr")
      kind = !closing && startsBlock ? tag : "p"
    }
    inline += source.substring(from: position)
    flush()
    return blocks
  }

  /// 인라인 HTML을 굵게·기울임·링크가 있는 문자열로 바꾼다. 웹 주소가 아닌 링크는 글자만 남긴다.
  static func inlineText(from html: String) -> AttributedString {
    let source = html as NSString
    var result = AttributedString()
    var bold = 0
    var italic = 0
    var link: URL?

    func append(_ raw: String) {
      let text = raw.replacingOccurrences(
        of: #"[ \t\r\n]+"#, with: " ", options: .regularExpression
      ).decodedHTMLEntities
      guard !text.isEmpty else { return }
      var part = AttributedString(text)
      var intent: InlinePresentationIntent = []
      if bold > 0 { intent.insert(.stronglyEmphasized) }
      if italic > 0 { intent.insert(.emphasized) }
      if !intent.isEmpty { part.inlinePresentationIntent = intent }
      if let link {
        part.link = link
        part.underlineStyle = .single
      }
      result += part
    }

    var position = 0
    for match in anyTag.matches(in: html, range: NSRange(location: 0, length: source.length)) {
      append(
        source.substring(
          with: NSRange(location: position, length: match.range.location - position)))
      position = NSMaxRange(match.range)
      let closing = match.range(at: 1).length > 0
      switch source.substring(with: match.range(at: 2)).lowercased() {
      case "strong", "b": bold = max(0, bold + (closing ? -1 : 1))
      case "em", "i": italic = max(0, italic + (closing ? -1 : 1))
      case "br": result += AttributedString("\n")
      case "a":
        let href = attribute("href", in: source.substring(with: match.range(at: 3)))
        link = closing ? nil : href.flatMap(webURL)
      default: break
      }
    }
    append(source.substring(from: position))
    return result
  }

  /// 웹 소식 스킨과 같은 기준(450자마다 1분)으로 계산한 읽는 시간.
  static func readingMinutes(_ html: String) -> Int {
    max(1, (html.nuboSingleLineText.utf16.count + 449) / 450)
  }

  private static func webURL(_ value: String) -> URL? {
    guard let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased())
    else { return nil }
    return url
  }

  private static func attribute(_ name: String, in attributes: String) -> String? {
    let pattern = expression(#"\b\#(name)\s*=\s*["']([^"']+)["']"#)
    let source = attributes as NSString
    let range = NSRange(location: 0, length: source.length)
    guard let match = pattern.firstMatch(in: attributes, range: range) else { return nil }
    return source.substring(with: match.range(at: 1)).decodedHTMLEntities
  }
}

extension String {
  /// 태그와 엔티티를 걷어 낸 한 줄 텍스트. 발췌문과 읽는 시간에 쓴다.
  var nuboSingleLineText: String {
    replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
      .decodedHTMLEntities
      .replacingOccurrences(of: #"[\s\u00A0]+"#, with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// HTML 엔티티를 한 번만 푼다. &amp;를 마지막에 풀어 두 번 이스케이프한 글자를 보존한다.
  var decodedHTMLEntities: String {
    guard contains("&") else { return self }
    var result = ""
    var rest = self[...]
    while let start = rest.range(of: "&#") {
      result += rest[..<start.lowerBound]
      rest = rest[start.lowerBound...]
      let body = rest.dropFirst(2).prefix(8)
      if let end = body.firstIndex(of: ";") {
        let digits = body[..<end]
        let isHex = digits.first == "x" || digits.first == "X"
        let code = isHex ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        if let code, let scalar = Unicode.Scalar(code) {
          result.unicodeScalars.append(scalar)
          rest = rest[rest.index(after: end)...]
          continue
        }
      }
      result += "&#"
      rest = rest.dropFirst(2)
    }
    result += rest
    return
      result
      .replacingOccurrences(of: "&nbsp;", with: " ")
      .replacingOccurrences(of: "&lt;", with: "<")
      .replacingOccurrences(of: "&gt;", with: ">")
      .replacingOccurrences(of: "&quot;", with: "\"")
      .replacingOccurrences(of: "&apos;", with: "'")
      .replacingOccurrences(of: "&amp;", with: "&")
  }
}

/// 본문 블록을 앱 글꼴과 색으로 그린다. 링크는 시스템 브라우저로 연다.
struct ArticleBody: View {
  private let blocks: [ArticleBlock]
  let apiBaseURL: URL?
  let width: CGFloat

  init(html: String, apiBaseURL: URL?, width: CGFloat) {
    blocks = ArticleParser.blocks(from: html)
    self.apiBaseURL = apiBaseURL
    self.width = width
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
        switch block {
        case .heading(let html):
          text(html).font(SenstaTheme.display(21, relativeTo: .title3))
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
        case .paragraph(let html):
          text(html)
        case .quote(let html):
          text(html)
            .foregroundStyle(SenstaTheme.secondary)
            .padding(.leading, 16)
            .overlay(alignment: .leading) {
              Rectangle().fill(SenstaTheme.outline).frame(width: 2)
            }
        case .listItem(let html, let number):
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(number.map { "\($0)." } ?? "•").foregroundStyle(SenstaTheme.secondary)
              .frame(minWidth: 16, alignment: .leading)
            text(html)
          }
        case .image(let source, let description):
          ArticleImage(
            url: apiBaseURL.flatMap { MediaURLResolver.url(for: source, apiBaseURL: $0) },
            description: description, width: width)
        case .divider:
          Divider().padding(.vertical, 4)
        }
      }
    }
    .font(.body)
    .lineSpacing(7)
    .textSelection(.enabled)
  }

  private func text(_ html: String) -> some View {
    Text(ArticleParser.inlineText(from: html))
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// 원래 비율로 보여 주는 기사 사진.
struct ArticleImage: View {
  let url: URL?
  let description: String
  let width: CGFloat
  @State private var ratio: CGFloat = 1.5

  var body: some View {
    CachedAsyncPhotoImage(
      url: url, targetSize: CGSize(width: width, height: 1),
      onLoad: { ratio = min(max($0.width / $0.height, 0.4), 4) }
    ) { phase in
      if case .success(let image) = phase {
        image.resizable().scaledToFit()
      } else {
        Rectangle().fill(SenstaTheme.container)
      }
    }
    .frame(maxWidth: .infinity)
    .aspectRatio(ratio, contentMode: .fit)
    .accessibilityElement()
    .accessibilityAddTraits(.isImage)
    .accessibilityLabel(description.isEmpty ? "기사 사진" : description)
  }
}
