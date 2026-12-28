import Foundation
import Testing

@testable import SENSTA

struct CommentStickerTests {
  private let tag = #"<img class="nubo-sticker" src="/upload/sticker/1.webp" alt="[이모티콘]"/>"#

  @Test func splitsStickerFromBodyWithoutRelyingOnAttributeOrder() throws {
    let (body, stickers) = CommentSticker.split("좋은 사진이에요<p>\(tag)</p>")
    #expect(body.nuboPlainText == "좋은 사진이에요")
    let sticker = try #require(stickers.first)
    #expect(stickers.count == 1)
    #expect(sticker.html == tag)
    #expect(sticker.url.absoluteString == "https://sensta.me/upload/sticker/1.webp")
    #expect(sticker.description == "[이모티콘]")

    let reordered = CommentSticker.split(
      #"<IMG alt='웃음' src='https://sensta.me/upload/a.webp' class='nubo-sticker big'>"#)
    #expect(reordered.stickers.first?.url.absoluteString == "https://sensta.me/upload/a.webp")
    #expect(reordered.stickers.first?.description == "웃음")
  }

  @Test(arguments: [
    "https://evil.example/a.png", "//evil.example/a.png", "https://sensta.me.evil.example/a.png",
    "http://sensta.me/a.png", "upload/a.png",
  ])
  func ignoresImagesFromOtherServers(source: String) {
    let (body, stickers) = CommentSticker.split(#"<img class="nubo-sticker" src="\#(source)">"#)
    #expect(body.isEmpty)
    #expect(stickers.isEmpty)
  }

  @Test func stickerOnlyCommentKeepsPictureAndReplyPreview() throws {
    let content = "<p>\(tag)</p>"
    let data = try JSONSerialization.data(withJSONObject: [
      "success": true, "error": "", "code": 0,
      "result": [
        "boardUid": 2, "totalCommentCount": 1,
        "comments": [
          [
            "uid": 31, "replyUid": 31, "postUid": 10,
            "writer": ["uid": 7, "name": "사진가", "profile": "", "signature": ""],
            "like": 0, "liked": false, "submitted": 1_778_000_000_000 as Int64, "status": 0,
            "content": content,
          ]
        ],
      ],
    ])
    let page = try JSONDecoder().decode(PhotoCommentsResponseDTO.self, from: data)
      .makePage(boardID: 2, postID: 10, page: 1)
    let comment = try #require(page.comments.first)
    #expect(comment.content.isEmpty)
    #expect(comment.stickers.count == 1)
    #expect(comment.preview == "[이모티콘]")
  }

  @Test func editingCommentSendsOriginalStickerTagBack() throws {
    let request = try PhotoCommentManagementEndpoint.modifyRequest(
      baseURL: URL(string: "https://sensta.me/goapi/")!, boardID: 2, postID: 10, commentID: 31,
      content: "a < b", stickers: CommentSticker.split("<p>\(tag)</p>").stickers)
    let body = try #require(
      JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
    #expect(body["content"] as? String == "a &lt; b<p>\(tag)</p>")
  }
}
