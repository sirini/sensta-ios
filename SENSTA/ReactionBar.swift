import SwiftUI

/// 여러 화면이 함께 쓰는 리액션 줄. 칩을 누르면 바로 남기거나 취소하고 마지막 버튼은 전체 목록을 연다.
struct ReactionBar: View {
  let state: ReactionState
  var maxKinds = Int.max
  let identifier: (String) -> String
  let onSelect: (PhotoReaction) -> Void
  @State private var showsPicker = false

  var body: some View {
    let chips = state.visible(maxKinds: maxKinds)
    let hiddenKinds = state.present.filter { !chips.contains($0) }.count
    FlowLayout(spacing: 6) {
      ForEach(chips) { reaction in
        ReactionChip(
          reaction: reaction, count: state.count(reaction), isSelected: state.mine == reaction
        ) { onSelect(reaction) }
        .accessibilityIdentifier(identifier(reaction.rawValue))
      }
      Button {
        showsPicker = true
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "face.smiling")
          if hiddenKinds > 0 { Text("+\(hiddenKinds)").monospacedDigit() }
        }
        .modifier(ReactionChipStyle(isSelected: false))
      }
      .buttonStyle(.plain)
      .accessibilityLabel("리액션 추가")
      .accessibilityIdentifier(identifier("reaction-add"))
    }
    .sensoryFeedback(.selection, trigger: state.mine)
    .sheet(isPresented: $showsPicker) {
      ReactionPicker(state: state) { reaction in
        showsPicker = false
        onSelect(reaction)
      }
    }
  }
}

private struct ReactionChip: View {
  let reaction: PhotoReaction
  let count: Int
  let isSelected: Bool
  let action: () -> Void
  @State private var bounce = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        if reaction == .like && !isSelected {
          Image(systemName: "heart")
        } else {
          Text(reaction.emoji)
            .phaseAnimator([1.0, 0.5, 1.2, 1.0], trigger: bounce) { content, scale in
              content.scaleEffect(scale)
            } animation: { _ in
              .spring(duration: 0.18)
            }
        }
        if count > 0 {
          Text(count.formatted(.number.notation(.compactName)))
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(count)))
            .animation(reduceMotion ? nil : .snappy, value: count)
        }
      }
      .modifier(ReactionChipStyle(isSelected: isSelected))
    }
    .buttonStyle(.plain)
    .onChange(of: isSelected) { _, selected in
      if selected && !reduceMotion { bounce += 1 }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(isSelected ? "\(reaction.label) 취소" : reaction.label)
    .accessibilityValue("\(count)개")
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }
}

private struct ReactionChipStyle: ViewModifier {
  let isSelected: Bool

  func body(content: Content) -> some View {
    content
      .font(.subheadline.weight(.semibold))
      .padding(.horizontal, 10)
      .frame(minWidth: 44, minHeight: 36)
      .background {
        RoundedRectangle(cornerRadius: SenstaTheme.cornerRadius)
          .fill(isSelected ? AnyShapeStyle(SenstaTheme.dot.opacity(0.18)) : AnyShapeStyle(.fill))
          .strokeBorder(isSelected ? SenstaTheme.dot : .clear, lineWidth: 1)
      }
      // 보이는 칩은 낮게 유지하면서 누를 수 있는 높이는 44pt를 지킨다.
      .padding(.vertical, 4)
      .contentShape(Rectangle())
  }
}

private struct ReactionPicker: View {
  let state: ReactionState
  let onSelect: (PhotoReaction) -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        LazyVGrid(
          columns: Array(
            repeating: GridItem(.flexible(), spacing: 4),
            count: dynamicTypeSize.isAccessibilitySize ? 2 : 5),
          spacing: 4
        ) {
          ForEach(PhotoReaction.allCases) { reaction in
            let isSelected = state.mine == reaction
            Button {
              onSelect(reaction)
            } label: {
              VStack(spacing: 4) {
                Text(reaction.emoji).font(.title)
                Text(reaction.label)
                  .font(.caption2)
                  .foregroundStyle(SenstaTheme.secondary)
                  .lineLimit(1)
                  .minimumScaleFactor(0.8)
              }
              .frame(maxWidth: .infinity)
              .padding(.vertical, 10)
              .background(
                isSelected ? SenstaTheme.dot.opacity(0.18) : .clear,
                in: RoundedRectangle(cornerRadius: SenstaTheme.cornerRadius)
              )
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isSelected ? "\(reaction.label) 취소" : reaction.label)
            .accessibilityValue("\(state.count(reaction))개")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("reaction-picker-\(reaction.rawValue)")
          }
        }
        .padding(12)
      }
      .navigationTitle("마음에 드는 반응을 골라 보세요")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } }
      }
      .senstaScreenStyle()
    }
    .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    .presentationDragIndicator(.visible)
  }
}

/// 게시글 리액션 줄. 로그인하지 않았으면 onLogin으로 넘긴다.
struct PostReactionBar: View {
  let post: PhotoPost
  let boardID: Int?
  let account: AccountSession?
  var maxKinds = Int.max
  let identifier: (String) -> String
  let onLogin: () -> Void

  var body: some View {
    let state = account?.postReactions.state(for: post) ?? post.reactions
    VStack(alignment: .leading, spacing: 4) {
      ReactionBar(state: state, maxKinds: maxKinds, identifier: identifier) { reaction in
        guard let account, account.user != nil else {
          onLogin()
          return
        }
        guard let boardID else { return }
        let next = state.mine == reaction ? nil : reaction
        Task {
          await account.postReactions.set(next, post: post, boardID: boardID, account: account)
        }
      }
      if let error = account?.postReactions.errors[post.id] {
        Text(error).font(.caption).accessibilityIdentifier(identifier("reaction-error"))
      }
    }
  }
}

/// 내용 길이에 따라 다음 줄로 넘기는 배치. 큰 글자에서도 칩이 잘리지 않는다.
struct FlowLayout: Layout {
  var spacing: CGFloat = 8
  var lineSpacing: CGFloat = 0

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    arrange(width: proposal.width ?? .infinity, subviews: subviews).size
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let frames = arrange(width: bounds.width, subviews: subviews).frames
    for (subview, frame) in zip(subviews, frames) {
      subview.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        proposal: ProposedViewSize(frame.size))
    }
  }

  private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
    var frames: [CGRect] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    var lineHeight: CGFloat = 0
    var usedWidth: CGFloat = 0
    for subview in subviews {
      var size = subview.sizeThatFits(.unspecified)
      if size.width > width {
        size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
      }
      if x > 0, x + size.width > width {
        x = 0
        y += lineHeight + lineSpacing
        lineHeight = 0
      }
      frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
      x += size.width + spacing
      lineHeight = max(lineHeight, size.height)
      usedWidth = max(usedWidth, x - spacing)
    }
    return (CGSize(width: usedWidth, height: y + lineHeight), frames)
  }
}
