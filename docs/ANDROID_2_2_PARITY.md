# Android 2.2.0 기능을 iOS로 옮기기

2026-12-24 기준이다. Android 2.2.0에 넣은 리액션·소식·전시 디자인을 iOS에 옮길 때 이 문서부터 읽는다.
API는 운영 `sensta.me` 응답과 GOAPI 소스로 확인했다. 아래 iOS 관련 내용은 `ee65e47` 소스 기준이다.
1~4단계는 iOS 1.1에 반영했으며 진행 상태는 [프로젝트 상태](PROJECT_STATUS.md)에 있다.

## 먼저 확인할 것

1. **서버 배포**: 아래 세 가지는 GOAPI `448f201`에 있으며 2026-12-24 운영에 배포했다. 실제 계정으로는
   아직 확인하지 않았으므로 iOS 실기기 테스트에서 함께 본다.
   - 내 댓글에 답글이 달리면 알림(type 3)과 푸시가 온다. 전에는 글 작성자에게만 알림이 갔다.
   - 여러 장을 올리면 상세의 사진 순서와 표지가 올린 순서를 따른다. 전에는 순서가 섞였다.
   - 푸시 데이터에 `boardId`(`photo`, `news`)가 들어간다. 메시지 알림에서는 빈 문자열이다.
2. **App Store 상태**: 마지막 기록은 2026-09-12의 `1.0 (2)` 심사 대기다. 새 버전 번호를 정하기 전에
   App Store Connect에서 현재 상태를 본다.

필요한 API는 모두 운영 중이라 새 서버 작업 없이 1~4단계를 개발할 수 있다. 배포 전에 받은 푸시에는
`boardId`가 없으므로 값이 없을 때도 처리한다.

## 권장 순서

### 1. 리액션

| API | 본문 |
| --- | --- |
| `PATCH /board/reaction` | `{ "boardUid": 2, "postUid": 101, "reaction": "fire" }` |
| `PATCH /comment/reaction` | `{ "boardUid": 2, "commentUid": 30, "reaction": null }` |

- 성공하면 `result`가 `{ "reactions": { "like": 3, … }, "myReaction": "fire" }`다. 이 값으로 화면을 확정한다.
- 목록·상세의 게시글과 댓글에도 `reactions`, `myReaction`이 있다. 로그인하지 않으면 `myReaction`은 `null`이다.
- **취소는 `"reaction": null`을 그대로 보내야 한다.** Swift가 자동으로 만드는 `Encodable`은 `nil`인 옵셔널의
  키를 빼 버리고, 서버는 키가 없는 요청을 거부한다. `encode(to:)`에서 `container.encode(reaction, forKey:)`를
  직접 부르고 본문에 `null`이 있는지 테스트한다.
- 한 사람이 한 대상에 하나만 남긴다. 다른 종류를 보내면 바뀐다.
- 모르는 종류는 무시하고, `reactions`가 없으면 `like`·`liked`로 채운다.

표시 순서와 이름은 웹·Android와 같다.

| key | 이모지 | 이름 | key | 이모지 | 이름 |
| --- | --- | --- | --- | --- | --- |
| `like` | ❤️ | 좋아요 | `support` | 🫂 | 응원해요 |
| `thumbsup` | 👍 | 공감해요 | `thanks` | 🙏 | 고마워요 |
| `love` | 😍 | 반했어요 | `coffee` | ☕ | 수고했어요 |
| `laugh` | 😂 | 웃겨요 | `idea` | 💡 | 유익해요 |
| `wow` | 😮 | 놀라워요 | `camera` | 📸 | 잘 찍었어요 |
| `clap` | 👏 | 잘했어요 | `rocket` | 🚀 | 기대돼요 |
| `celebrate` | 🎉 | 축하해요 | `eyes` | 👀 | 주목해요 |
| `fire` | 🔥 | 멋져요 | `hmm` | 🤔 | 글쎄요 |
| `perfect` | 💯 | 완벽해요 | `sad` | 😢 | 슬퍼요 |
| `best` | 🙌 | 최고 | `facepalm` | 🤦 | 아차 |

화면 규칙은 다음과 같다.

- 좋아요는 0개여도 보이고 나머지는 누가 남긴 종류만 칩으로 보인다. 마지막 `+`가 20종 전체를 연다.
- 칩을 누르면 바로 바뀌고, 실패하면 원래 값으로 돌아가며 안내한다. 내 리액션을 다시 누르면 취소한다.
- 홈에서 두 번 누르기는 좋아요를 남기기만 하고 취소하지 않는다.
- 요청 중인 대상은 다시 보내지 않는다. 요청보다 먼저 시작한 목록 응답이 새 값을 덮지 않게 한다.

바꿀 곳:

- `PhotoFeedModels.swift`의 `BoardPostDTO`·`PhotoPost`, `PhotoComments.swift`의 `CommentDTO`·`PhotoComment`에
  두 필드를 옵셔널로 추가한다.
- `PhotoPostLikes.swift`의 `PhotoPostLikes`를 리액션 상태로 넓힌다. 지금은 응답을 받은 뒤 개수를 직접 계산한다.
- 댓글은 `PhotoCommentsViewModel.toggleLike`를 바꾼다.
- `SENSTAApp.swift`의 UI 테스트용 가짜 서버(`body["liked"]`)도 새 경로를 받게 한다.

지금 배포된 iOS 앱은 그대로 동작한다. 다만 다른 리액션을 남긴 글은 좋아요를 안 한 것으로 보이고, 거기서
좋아요를 누르면 기존 리액션이 좋아요로 바뀐다.

### 2. 소식

소식은 `photo`와 같은 게시판 API를 쓴다. 게시판 `id`는 `news`, `uid`는 3이다(`photo`는 2).

| 동작 | 요청 |
| --- | --- |
| 목록 | `GET /board/list?id=news&page=1&option=0&keyword=` |
| 태그로 거르기 | 같은 요청에서 `option=3&keyword=태그` |
| 기사 | `GET /board/view?id=news&postUid=…&needUpdateHit=0&latestLimit=5` |
| 댓글·답글·리액션·삭제 | 사진과 같은 경로에 `boardUid` 3 |

- `PhotoFeedEndpoint`, `PhotoPostDetailEndpoint`가 `id=photo`로 고정돼 있고 공유 주소도 `/board/photo/`다.
  게시판을 인자로 받게 바꾼다. 소식의 공유 주소는 `https://sensta.me/board/news/{postUid}`다.
- `PhotoCommentsSection`은 `boardID`를 이미 받으므로 다시 쓸 수 있다.
- 대표 사진(`cover`)은 빈 문자열일 수 있다.
- 본문은 서버가 정화한 HTML이다. 2026-12-24 기사에는 `p`, `strong`, `br`, `h2`, `ul/li`, `hr`, `a`가 있었고
  빈 문단(`<p><br></p>`)이 많다. Android는 제목·문단·인용·목록·사진·구분선으로 나눠 그린다. 규칙과 테스트는
  `sensta.git/app/src/main/java/me/sensta/article/ArticleBlock.kt`와 그 테스트를 옮기면 된다.
- 읽는 시간은 태그를 뺀 글자 수를 450으로 나눠 올림하고, 최소 1분이다.
- 홈에는 최신 소식 5개를 한 줄로 약 5초마다 바꿔 보인다. 제목은 기사로, `소식`은 목록으로 간다.

### 3. 알림과 푸시가 맞는 화면으로 가게 하기

지금 iOS는 메시지가 아닌 알림을 모두 사진 상세로 연다. 소식 글 번호로 사진 상세를 부르면 서버가 거부한다.

- 앱 안 목록: `GET /home/noti/load`의 항목에 게시판 `id`가 이미 있다. `PhotoNotificationDTO`가 읽지 않으므로
  추가하고 `news`이면 기사로 연다. `markRead`와 `markAllRead`가 새 값을 빠뜨리지 않게 한다.
- 푸시: `RemoteNotificationDestination`에 소식 목적지를 추가한다. `boardId`가 없거나 비어 있으면 사진으로
  열어 보고, 실패하면 소식인지 확인한다. Android 2.2.0은 이 방법만 쓴다.
- 푸시 값은 모두 문자열이다: `type`, `postUid`, `fromUserUid`, `boardId`.
- type: 0 글 좋아요, 1 댓글 좋아요, 2 댓글, 3 답글, 4 메시지. 좋아요가 아닌 리액션은 알림을 만들지 않는다.
- 글 작성자가 자기 댓글에 답글을 받으면 type 3 하나만 온다.
- 푸시 문구는 소식에서도 `내 사진에…`로 온다. 서버 문구이며 이번에 바꾸지 않았다.

### 4. 전시 디자인

Android와 웹은 따뜻한 색을 버리고 무채색으로 바꿨다. 유채색은 리액션과 새 알림을 뜻하는 빨간 점뿐이다.
`SenstaTheme.swift`의 값을 바꾸면 대부분의 화면에 적용된다. iOS도 바꿀지는 제품 소유자에게 먼저 확인한다.

| SenstaTheme | 밝은 | 어두운 |
| --- | --- | --- |
| background, surface | `CCCCCC` | `303030` |
| surfaceLow | `DADADA` | `3B3B3B` |
| container | `D6D6D6` | `383838` |
| containerHigh | `F2F2F2` | `3F3F3F` |
| containerHighest | `C2C2C2` | `484848` |
| foreground | `1F1F1F` | `EDEDED` |
| secondary | `474747` | `BABABA` |
| outline / outlineVariant | `7A7A7A` / `ADADAD` | `8A8A8A` / `545454` |
| primary / onPrimary | `262626` / `F5F5F5` | `EDEDED` / `262626` |
| primaryContainer / onPrimaryContainer | `BEBEBE` / `1F1F1F` | `4B4B4B` / `EDEDED` |
| error | `A3121F` | `FFB4AB` |
| 새로 추가: 빨간 점 | `C8102E` | `EC4A5F` |
| 새로 추가: 작품 설명표 / 글자 | `F7F7F7` / `222222` | `454545` / `F2F2F2` |

모서리는 2~4, 큰 창은 8이다. 원본은 `sensta.git/app/src/main/java/me/sensta/ui/theme/DesignTokens.kt`에 있다.
`SenstaThemeTests.swift`가 색을 고정하므로 함께 바꾼다.

### 5. 다층 댓글 (선택)

댓글 응답에 `parentUid`(바로 위 댓글)와 `depth`가 있다. `replyUid`는 맨 위 댓글이라 지금 화면도 동작한다.
답글이 달린 답글을 지울 때 `PhotoCommentsViewModel.remove`는 `replyID`만 보므로 자리를 남기지 않고 지운 것으로
표시한다. 서버는 `(deleted)`로 남긴다. 정확히 맞추려면 `parentUid`로 판단한다.

## Android 실기기에서 나온 문제

같은 실수가 있는지 iOS에서도 본다.

- 홈 시차: 사진을 페이지보다 많이 움직이면 가장자리에 빈 띠가 보인다. 페이지보다 덜 움직이게 한다.
- 리액션 선택 창을 열었을 때 상태 표시줄 글자가 배경에 묻히지 않는지 본다.
- 무채색으로 바꾸면 배경과 `primary`가 같은 계열이 된다. 아이콘이 사라지지 않는지 두 테마에서 모두 본다.
- 읽은 알림을 너무 가는 글씨로 표시하지 않는다.

## 확인 목록

- [ ] 로그인 전 리액션을 누르면 로그인으로 안내한다.
- [ ] 사진·소식·댓글의 리액션을 남기고, 바꾸고, 취소하면 웹과 값이 같다.
- [ ] 비행기 모드에서 누르면 원래 값으로 돌아가고 안내한다.
- [ ] 홈·탐색·상세를 오가도 개수가 되돌아가지 않는다.
- [ ] 소식을 끝까지 넘기고, 태그로 거르고, 기사 댓글이 그 기사에 달린다.
- [ ] 소식 알림을 앱 안 목록과 푸시에서 눌러 기사가 열린다. 사진과 메시지 알림도 그대로 열린다.
- [ ] 다른 계정이 내 댓글에 답글을 달면 알림과 푸시가 온다.
- [ ] 가로·세로·정사각형 사진을 함께 올리면 상세 순서가 고른 순서와 같다.
- [ ] 큰 글자와 VoiceOver로 리액션 칩과 선택 창을 쓸 수 있다.

운영 데이터로 시험할 때는 테스트 글과 테스트 계정을 쓰고 끝나면 지운다.
