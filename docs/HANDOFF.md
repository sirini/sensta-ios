# 1.1 다음 버전 이어하기: 동의·소식 받기와 잘못된 표시

2026-12-28 기준 인수인계 문서다. **이 문서만 읽으면 시작할 수 있게** 공통 규칙과 API까지 모두 적었다.
같은 기능을 Android 2.3.0에서 먼저 구현했으므로 막히면 형제 저장소의 코드를 본다. 작업을 마치면 남길 내용만
[프로젝트 상태](PROJECT_STATUS.md)로 옮기고 이 파일은 지운다.

> 새 세션을 시작할 때: **docs/HANDOFF.md를 읽고 1단계부터 이어서 하자.**

## 시작하기 전에

- 이 작업은 Mac에서 한다. 리눅스 PC에서는 문서만 준비했고 **iOS 코드는 하나도 바꾸지 않았다.**
- `sensta-ios.git`, `sensta.git`, `nubo.git`, `goapi.git` 네 곳에서 `git pull --ff-only`를 한다.
- `scripts/check-environment.sh`를 돌린다. `GoogleService-Info.plist`와 `Config/*.local.xcconfig`는 저장소에 없으므로
  Mac에 있는 것을 쓴다.
- `1.1 (3)`의 심사 결과를 먼저 확인한다(2026-12-25 제출). 심사 중인 빌드는 바꾸지 않고 다음 버전 `1.2 (4)`에 담는 것을 권한다.
- 웹의 약관 조회가 `sensta.me`에 배포됐는지 확인한다. JSON이 나오면 배포된 것이고, 404면 아직이다.

  ```bash
  curl -i https://sensta.me/api/legal/versions
  ```

  배포 전에도 개발할 수 있다. 앱은 읽지 못하면 동의 기록만 건너뛰어야 하므로 이 상태도 시험 대상이다.

## 정해진 규칙

- 동의하지 않아도 **로그인과 읽기는 막지 않는다.** "나중에"를 고르면 앱을 켜 둔 동안 다시 묻지 않고, 사진을 올리려 할 때 다시 묻는다.
- 가입에 꼭 필요한 것은 이용약관 동의와 만 14세 이상 확인 두 가지다. 개인정보처리방침은 동의가 아니라 안내이므로 링크만 둔다.
  소식 받기는 선택이고 **처음에 꺼져 있어야 한다.** 대가로 포인트를 주지 않는다.
- 약관이 조금 바뀌면(`minor`) 알리기만 하고, 중요한 변경(`major`)만 글을 쓸 때 다시 동의를 받는다. 이번 개정은 `minor`다.
- 기존 회원(`newMember`가 거짓)에게는 환영 창을 띄우지 않는다.
- 새 약관과 방침(`2026-12-28`)은 `sensta.me`에서 **2027-01-06에 시행한다.** 그 전까지 동의를 남기는 문서는 `2026-12-25`다.
  날짜를 앱에 적어 넣지 말고 아래 조회의 `current`를 쓴다.
- 문구의 기준은 `../nubo.git/app/locales/ko.ts`의 `consent`다. API의 기준은 `../nubo.git/docs/API_CONTRACT_V1.md`의
  "동의 기록·소식 받기·연락받을 메일" 절이고, 동의 규칙의 기준은 `../nubo.git/docs/LEGAL_POLICIES.md`다.

## API

### 약관 정보 (공개, `Resp` 포장 없음)

`GET https://sensta.me/api/legal/versions`. **`/goapi/` 아래가 아니다.** 다른 요청에 쓰는 `apiBaseURL`에 붙이면 안 된다.
이름이 비슷한 `/api/legal/status`는 개인정보 처리 현황을 주는 다른 조회다.

```json
{ "terms":   { "current": "2026-12-25", "reagree": "",
               "announcement": { "version": "2026-12-28", "effective": "2027-01-06", "started": false,
                                 "change": "minor", "notice": { "ko": "…", "en": "…" } } },
  "privacy": { "current": "2026-12-25", "announcement": null },
  "mailReady": false, "newsletterIntro": "" }
```

- `announcement`는 예정되었거나 시행한 지 30일이 안 된 변경이고 없으면 `null`이다. 이미 확인했는지는 앱이 가린다.
- 마지막 약관 동의의 날짜가 `reagree`보다 앞서면 사진을 올릴 때 다시 동의를 받는다. 빈 값이면 해당 없다.
- `mailReady`가 거짓이면 연락받을 메일을, `newsletterIntro`가 비어 있으면 소식 받기를 묻지 않는다. 지금은 둘 다 꺼져 있다.
- 시행일을 모르면 서버가 503을 준다. 이때도 가입과 로그인을 막지 않고 동의 기록만 건너뛴다. 웹이 나중에 물어본다.

### 가입: 반드시 JSON

`POST auth/signup`과 `POST auth/verify` **둘 다에** `consent`를 넣는다. 이메일 인증을 거치면 `verify`에, 초대로 바로 가입되면
`signup`에 실린 값이 기록되는데 어느 쪽인지 앱은 미리 알 수 없다.

```json
{ "target": 12, "code": "123456", "id": "a@example.com", "password": "…", "name": "이름",
  "consent": { "termsVersion": "2026-12-25", "privacyVersion": "2026-12-25", "age14": true, "newsletter": false } }
```

- 지금처럼 폼으로 보내면 **오류 없이 문서 날짜만 사라진다.** `application/json`으로 바꾼다. `target`은 숫자다.
- 소식 받기를 묻지 않았으면 `newsletter` 키를 뺀다. `false`는 거절로 남는다. 자동으로 만든 `Encodable`은 `nil`인 옵셔널의
  키를 빼므로 `Bool?`이면 된다. 리액션 취소(`null`을 꼭 보내야 함)와 반대다.

### 로그인한 회원 (`Authorization: Bearer`)

| 요청 | 하는 일 |
| --- | --- |
| `GET auth/user/consent` | `{latest, newMember, loginEmail, contactEmail, blocked, history}`. `latest`는 종류별 마지막 기록 |
| `POST auth/user/consent` | `{items:[{kind, version, granted}], source}`. 한 번에 4개까지, 응답은 위와 같다 |
| `POST auth/user/contact` | `{email}`. 6자리 코드를 보낸다. `code` 10은 하루 5번 초과, 3은 쓸 수 없는 주소 |
| `POST auth/user/contact/verify` | `{code}`. 10분 안에 5번까지, 응답은 동의 상태 |
| `DELETE auth/user/contact` | 로그인 메일로 되돌린다. 응답은 동의 상태 |

- `kind`: `terms`, `terms_seen`, `privacy`, `age14`, `newsletter`. 앞의 셋은 `version`이 꼭 있어야 한다.
- 앱이 보내는 `source`: `welcome`, `write`, `notice`, `profile`.
- 기록 하나는 `{kind, version, granted, source, wording, created}`이고 `created`는 밀리초다. `history`는 `null`일 수 있다.
- `blocked`: 빈 값이면 메일이 닿는다. `relay`(애플 가리기 메일), `none`(주소 없음) 말고 다른 값은 되돌아온 주소이며 종류가 정해져 있지 않다.

## 1단계. 동의 남기기

| 할 일 | 파일 |
| --- | --- |
| `signup`, `verifySignup`을 JSON으로 바꾸고 `consent` 추가. 폼이 남는 곳은 `signin`, `googleSignin` 등이다 | `SENSTA/AccountSession.swift`의 `AccountEndpoint` |
| `signup-policy` 단추 하나를 두 가지 필수 확인과 선택(소식 받기)으로 나누기 | `SENSTA/EmailSignupView.swift` |
| Apple·Google 첫 로그인 뒤 환영 창 | `SENSTA/AccountSession.swift`, `SENSTA/AccountView.swift` |
| 기기에만 저장하던 동의(`policyVersion`)를 서버 기록과 합치기 | `SENSTA/PhotoUpload.swift`의 `PhotoUploadModel` |
| 약관 변경 안내 카드 | 새 파일. 탐색·소식·알림·계정 화면 |
| 소식 받기, 연락받을 메일, 내 동의 기록 | `SENSTA/AccountView.swift` |

Android에서 정한 동작이다. 두 앱을 같게 맞춘다.

- **환영 창**: `newMember`가 참이고 `latest.terms`가 없을 때 한 번. `terms`, `privacy`, `age14`(물었으면 `newsletter`)를
  `source: "welcome"`으로 남긴다. 창 밖을 눌러 닫는 것도 "나중에"로 본다. 업적 축하창과 겹치면 환영 창이 먼저다.
- **업로드**: 운영 원칙 체크와 약관 동의를 하나로 합쳤다. 아래 순서로 판단하고 `source: "write"`로 남긴다.
  1. 약관 정보나 내 동의 상태를 읽지 못했으면 이 기기에 저장된 동의로 판단한다. 서버에는 남기지 않는다.
  2. 새 회원인데 기록이 없거나 `reagree`에 걸리면 묻는다(기록 없는 새 회원에게는 나이도 묻는다).
  3. 서버에 약관 동의가 있으면 묻지 않는다.
  4. 기록이 없는 기존 회원은 이 기기에서 확인한 적이 없을 때만 묻는다. 지금 동작과 같다.
  - 기록을 저장하지 못해도 업로드는 계속한다.
- **변경 안내 카드**: 첫 피드와 사진 상세에는 띄우지 않는다. "확인했어요"를 누르면 `terms_seen`과 `privacy`를
  `source: "notice"`로 남긴다. 이미 본 약관은 `terms`와 `terms_seen` 중 늦은 날짜로 판단한다. 비회원은 `UserDefaults`에 기억하고,
  회원은 동의 상태를 읽은 뒤에 띄운다.
- **소식 받기**: 바꾸면 "12월 28일, 소식 받기를 시작했어요"처럼 날짜를 알려 준다. 이미 받고 있는 회원은 `newsletterIntro`가
  비어 있어도 끌 수 있어야 한다.
- 로그아웃하거나 계정이 바뀐 뒤 늦게 온 응답은 버린다.
- **애플 가리기 메일**: `blocked`가 `relay`이면 다른 주소를 권하되 강요하지 않는다. Apple 로그인으로 가입할 때 다른 주소를
  필수로 받으면 심사 지침에 어긋날 수 있다.
- 웹에는 소식 받기를 따로 권하는 카드도 있지만 앱에는 넣지 않았다. 소식 메일을 켤 때 제품 소유자와 정한다.

참고할 Android 코드: 판단 규칙 `domain/…/model/auth/NuboConsent.kt`, 흐름 `app/…/viewmodel/ConsentViewModel.kt`,
화면 `app/…/ui/consent/`와 `ui/screen/profile/ProfileConsentSection.kt`.

## 2단계. 잘못된 표시 고치기

### 알림 문구 (`SENSTA/PhotoNotifications.swift`)

`PhotoNotification.message`의 `default`가 모르는 알림을 모두 메시지로 적는다. 4만 메시지로 두고 아래를 넣는다.

| type | 문구 | 보낸 사람 이름 |
| --- | --- | --- |
| 5 | 찜한 상품의 가격을 내렸습니다 | 붙인다 |
| 6 | 찜한 상품의 거래 상태를 바꿨습니다 | 붙인다 |
| 7 | 거래 완료 확인을 요청했습니다 | 붙인다 |
| 8 | 거래 완료를 확인했습니다 | 붙인다 |
| 9 | 거래 후기를 남겼습니다 | 붙인다 |
| 10 | 내 구매 정보가 끝난 것 같다고 알려 주었습니다 | 붙인다 |
| 11 | 여러 회원이 알려 주어 내 구매 글을 종료로 바꿨습니다 | 없음 |
| 12 | 내 구매 정보가 추천을 받아 포인트를 받았습니다 | 없음 |
| 13 | 관심 키워드가 들어간 글을 올렸습니다 | 붙인다 |
| 14 | 레벨이 올랐습니다 | 없음 |
| 15 | 다시 보기로 한 글을 볼 시간입니다 | 없음 |
| 16 | 내 글이 첫 화면에 다시 소개됐습니다 | 없음 |
| 17 | 올린 이모티콘의 검토가 끝났습니다 | 없음 |
| 그 밖 | 새 알림이 있습니다 | 없음 |

`systemImage`의 `default`도 메시지 그림이므로 4에만 쓰고 나머지는 종 모양으로 바꾼다. `postUid`가 0인 알림(14, 17)은
누르면 읽음으로만 바꾸고 글을 열지 않는다. 0~3의 문구는 지금 것을 그대로 둔다.

### 이모티콘 댓글 (`SENSTA/PhotoPostDetailView.swift`, `SENSTA/PhotoCommentManagement.swift`)

댓글 본문 끝에 아래 태그가 붙는다. `nuboPlainText`가 태그를 모두 지워 이모티콘만 있는 댓글은 빈 댓글이 된다.

```html
<p><img class="nubo-sticker" src="/upload/…" alt="[이모티콘]"/></p>
```

- 태그를 떼어 그림(Android는 96dp)으로 보여 주고 `alt`를 접근성 이름으로 쓴다. 속성의 순서에 기대지 않는다.
- `sensta.me`의 그림만 불러온다. `//다른서버`나 다른 도메인의 주소는 버린다.
- **댓글을 고칠 때 이모티콘이 사라지지 않게 한다.** 서버는 원래 댓글에 있던 이모티콘 태그만 받아들이므로, 고친 글자를
  이스케이프한 뒤 원래 태그를 그대로 다시 붙여 보낸다. Android에서 작업하다 찾은 문제다.
- 답글을 쓸 때 보이는 원문 미리보기도 비지 않게 `alt`를 보여 준다.

푸시의 `boardId`로 소식 기사를 여는 것은 iOS 1.1에 이미 있다.

## 확인할 것

- [ ] 계약 테스트: 가입·인증 본문이 JSON이고 네 이름이 그대로 들어간다. 묻지 않은 `newsletter`는 키가 없다.
- [ ] 계약 테스트: 약관 정보 주소가 `/goapi/`를 거치지 않는다. `history: null`과 `announcement: null`을 읽는다.
- [ ] 이메일로 가입하면 웹의 `/admin` 회원 관리에 약관, 방침, 만 14세 확인이 문서 날짜와 함께 남는다.
- [ ] Apple·Google로 처음 가입하면 환영 창이 한 번 뜨고, "나중에"를 골라도 사진을 볼 수 있다. 올릴 때 다시 묻는다.
- [ ] 기존 회원에게는 환영 창이 뜨지 않는다. 앱에서 동의한 회원이 웹에 로그인하면 웹이 다시 묻지 않는다.
- [ ] 약관 정보를 읽지 못해도(404, 503, 비행기 모드) 가입, 로그인, 업로드가 막히지 않는다.
- [ ] 알림 type 5 이상이 메시지로 보이지 않는다.
- [ ] 이모티콘만 있는 댓글이 보이고, 댓글을 고쳐도 이모티콘이 남는다.
- [ ] 환영 창과 안내 카드를 Dynamic Type, VoiceOver, 동작 줄이기, 밝은·어두운 화면에서 본다.

테스트도 운영 `sensta.me`에 기록된다. 테스트 계정을 쓴다. **동의 기록은 고치거나 지울 수 없다.**

## App Store에 낼 때

- 연락받을 메일과 소식 메일 때문에 이메일 주소의 용도에 마케팅을 더해야 하는지 App Store Connect의 앱 개인정보와
  `PrivacyInfo.xcprivacy`를 제출 전에 확인한다.
- 실제 회원에게 메일을 보내기 전에는 제품 소유자에게 문구를 먼저 확인받는다.

## 나중에 고를 새 기능

웹에만 있는 기능의 후보는 `../sensta.git/docs/PROJECT_STATUS.md`의 "고를 수 있는 새 기능"에 있다. 제품 소유자와 정한 뒤 한다.
