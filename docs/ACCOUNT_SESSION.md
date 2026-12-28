# 계정 로그인과 세션

## 구현 범위

기존 SENSTA 이메일·비밀번호 계정으로 로그인하고, 내 공개 프로필로 이동하며, 로그아웃한다.
피드 우상단 로그인 화살표 또는 내 프로필 사진에서 iOS 기본 Form 시트를 연다.
계정 이름 옆에도 기존 `profile` 응답의 사진을 표시하며, 사진이 없거나 로딩에 실패하면 기본 인물
아이콘을 표시한다. 시트는 절반 높이·시스템 블러로 시작하고 입력·프로필 탐색 때 확장한다.
접근성 큰 글자에서는 전체 높이를 사용하며, 투명도 줄이기 설정이면 불투명 배경으로 전환한다. 공개 사진 감상은 로그인 없이 유지한다.
게시글 상세에서 좋아요·취소를 제공하고 피드에 수치를 공유한다. 본문 아래에서 댓글 작성·답글과
댓글 좋아요·취소와 본인 댓글 수정·삭제를 제공한다. Google 로그인은 설정이 준비된 빌드에서 공식
다색 G 자산과 현지화 문구를 사용한 단일 버튼으로 제공한다. Apple 로그인은 Apple 기본 버튼과 서버
발급 일회성 nonce를 사용하며, 기존 계정에는 로그인 후 명시적으로 Apple ID를 연결한다.
이메일 회원가입은 서버 정책을 먼저 확인한 뒤 이메일 인증 또는 초대 코드 방식으로 제공한다.
이메일 로그인 제출은 48pt 파란색 캡슐 버튼이며 회원가입은 그 아래의 독립된 이동 행으로 구분한다.
비밀번호 재설정은 로그인 이메일을 이어받아 공개 메일 요청으로 제공한다. 등록 여부와 관계없이 같은 완료
안내를 표시해 계정 존재 여부를 노출하지 않는다. 로그인 후 내 작품 스튜디오에서 본인의 공개·비공개
사진 작품과 집계·정렬·페이지 추가 로드를 제공한다.
로그인한 사용자는 계정 화면에서 `DELETE`를 직접 입력한 뒤 계정과 연결 데이터를 영구 삭제할 수 있다.
Apple ID가 연결된 계정은 새 Apple 인증을 한 번 더 거쳐 해당 승인까지 함께 폐기한다.

## 기존 Android/GOAPI 계약

| 동작 | 요청 | 처리 |
| --- | --- | --- |
| 로그인 | `POST /auth/signin`, form `id`, `password` | `uid`, `name`, `id`, `blocked`, `token`, `refresh` |
| 가입 정책 | `GET /auth/signup/status` | `verified_email`, `invite_only`, `disabled`와 메일·OAuth 가능 여부 |
| 이메일 가입 | `POST /auth/signup`, JSON `id`, `password`, `name`, `invite`, `consent`(선택) | 즉시 완료 또는 인증 대상 UID 반환 |
| 가입 인증 | `POST /auth/verify`, JSON `target`(숫자), `code`, `id`, `password`, `name`, `consent`(선택) | 6자리 이메일 코드 소비 후 계정 생성 |
| 비밀번호 재설정 | `POST /auth/reset-password`, JSON `email` | 계정 존재 여부와 무관한 성공 응답, 10분짜리 1회용 웹 변경 링크 |
| 내 작품 스튜디오 | `GET /board/my/studio?id=photo&page&limit&sort`, Bearer access token | JWT 본인의 공개·비공개 작품, 집계와 정렬·페이지 정보 |
| Google 로그인 | `POST /auth/android/google`, form `id_token` | Android와 같은 Web client audience를 검증하고 같은 token 쌍 반환 |
| Apple nonce | `POST /auth/apple/nonce` | 5분 안에 한 번만 쓸 로그인 nonce 반환 |
| Apple 로그인 | `POST /auth/apple`, JSON `identityToken`, `nonce`, `name` | Apple subject에 연결된 계정의 token 쌍 반환 또는 새 계정 생성 |
| Apple 연결 상태 | `GET /auth/apple/status`, Bearer access token | 현재 계정의 Apple ID 연결 여부 반환 |
| Apple 계정 연결 | `POST /auth/apple/link/nonce`, `POST /auth/apple/link`, Bearer access token | 현재 계정과 Apple ID를 모두 증명한 뒤 연결 |
| 일반 계정 삭제 | `DELETE /auth/account`, JSON `confirmation`, Bearer access token | 정확한 `DELETE` 확인 뒤 계정과 연결 데이터 삭제 |
| Apple 계정 삭제 | `POST /auth/apple/delete/nonce`, `DELETE /auth/apple/account`, Bearer access token | 새 identity token·authorization code를 검증하고 Apple refresh token을 폐기한 뒤 계정 삭제 |
| 세션 확인 | `GET /auth/load`, Bearer access token | 존재하는 비차단 계정만 로그인 상태로 표시 |
| 토큰 갱신 | `POST /auth/android/refresh`, JSON `refresh` | access/refresh 쌍을 교체한 뒤 세션 확인 재시도 |
| 로그아웃 | `POST /auth/logout`, Bearer access token | 로컬 삭제 성공 후 서버에도 폐기를 요청 |

GOAPI와 Android·NUBO 요청 계약은 변경하지 않는다. 로그인 비밀번호는 해시하거나 공백을 제거하지
않으며 HTTPS form으로 전달한다. 이메일 양끝 공백만 제거한다. `/auth/android/refresh`는 플랫폼 검사가
없는 기존 네이티브 계약이다. 서버가 사용자별 refresh token을 관리하는 기존 정책도 그대로 따른다.

Google 공식 iOS SDK가 iOS client ID로 인증 화면을 열고 Web 유형 server client ID를 audience로 하는
ID token을 GOAPI에 전달한다. server client ID는 Android의 `google_web_client_id` 및 운영
`OAUTH_GOOGLE_ANDROID_CLIENT_ID`와 같아야 한다. 앱은 access/refresh 쌍을 Keychain에 저장하기 전에는
로그인 계정을 화면에 공개하지 않는다. client ID 설정이 없는 빌드에서는 Google 버튼을 숨기며 이메일
로그인에는 영향을 주지 않는다. ID token은 로그나 저장소에 기록하지 않는다. Google 버튼은 공식 원본
로고의 색상·비율과 지정 여백을 유지하고, 라이트 모드의 neutral 및 다크 모드의 dark 브랜드 색상을
사용한다.

Apple의 안정적인 `sub`를 계정 식별자로 저장하고 이메일을 식별자로 사용하지 않는다. GOAPI는 Apple
공개 키의 `kid`와 RS256 서명, issuer, 허용 audience, 만료·발급 시각, nonce, 이메일 검증 상태를
확인한다. nonce 원문은 DB에 저장하지 않으며 digest만 짧게 보관하고 성공한 검증에서 원자적으로
소비한다. 기존 SENSTA 이메일과 일치해도 자동 병합하지 않는다. 사용자가 이메일 또는 Google로 기존
계정에 먼저 로그인한 뒤 계정 화면의 Apple 기본 버튼으로 연결한다. Apple로 처음 인증한 새 이메일은
서버 가입 정책이 `verified_email`일 때만 새 계정으로 만든다. Apple이 이름을 주는 첫 인증에서만
닉네임 후보로 사용하며 서버가 길이와 HTML 문자를 다시 정리한다. ID token과 nonce는 로그나 로컬
저장소에 남기지 않는다. Apple 인증 실패는 소셜 버튼 바로 아래에서 안내한다. 같은 이메일의 기존 계정,
허용되지 않은 audience, 만료된 nonce, 이메일 검증 실패는 사용자가 다음 조치를 알 수 있는 문구로
구분하되 토큰과 내부 서버 오류는 표시하지 않는다.

Apple 연결 계정 탈퇴에는 로그인·연결과 분리된 5분짜리 nonce를 사용한다. 앱이 같은 Apple 인증 결과의
identity token과 일회용 authorization code를 서버로 보내면, GOAPI가 App ID audience와 연결 subject를
현재 JWT 계정에 다시 대조한다. 서버는 Apple `/auth/token`에서 refresh token을 얻고 `/auth/revoke`가
성공한 뒤에만 로컬 계정 삭제를 시작한다. 교환·폐기 실패 시 로컬 계정과 Keychain 세션은 유지한다.
GOAPI에는 `OAUTH_APPLE_TEAM_ID`, `OAUTH_APPLE_KEY_ID`와 `.p8` 원문 또는 파일 경로가 필요하며 private
key와 Apple token은 로그·응답·저장소에 남기지 않는다.

## 저장과 오류 복구

- access/refresh 쌍만 API base URL과 bundle ID로 구분한 Keychain 단일 항목에 저장한다.
  `WhenUnlockedThisDeviceOnly`를 사용해 기기 간 동기화·백업 이동을 하지 않는다.
- 사용자 정보는 메모리에만 유지한다. 로그인 비밀번호는 요청 직후 지우고, 가입 비밀번호와 인증 코드는
  이메일 인증이 끝나거나 가입 화면을 벗어날 때 지운다.
- 인증 URLSession은 ephemeral이며 쿠키·디스크 캐시·HTTP 리다이렉트를 사용하지 않는다.
- 앱 시작 시 저장된 access token으로 계정을 확인하고, HTTP 401일 때만 refresh를 한 번 시도한다.
  회전된 토큰은 후속 계정 조회 전에 저장한다. 중복 세션 작업은 실행하지 않는다.
- 통신 실패는 저장된 세션을 보존하고 재시도를 제공한다. 서버가 만료·무효 토큰을 거부하면 삭제하고
  다시 로그인을 요청한다. 차단 계정은 로그인 완료로 표시하지 않는다.
- Keychain 저장·삭제 실패를 성공으로 표시하지 않는다. 로그아웃 시 로컬 삭제가 먼저 완료되며,
  오프라인이면 서버 폐기는 완료되지 않을 수 있다. 서버의 access token 만료 정책은 유지한다.
- 공개 콘텐츠 조회는 익명으로 유지한다. 상세의 좋아요 컨트롤은 별도의 인증된 `/board/view`로
  개인별 상태와 게시판·게시글 UID를 대조한다. `/board/like`에는 `boardUid`, `postUid`, `liked`만
  전달하고 사용자 UID는 서버의 JWT에서 얻는다.
- 비밀번호 재설정은 인증 정보나 쿠키 없이 JSON 이메일만 전송한다. 앱은 서버 성공 뒤에도 해당 계정의
  존재 여부를 단정하지 않으며, 메일 링크의 10분 만료·1회 소비와 새 비밀번호 입력은 기존 웹 흐름을
  사용한다. 메일 미설정과 통신 실패도 내부 상세를 노출하지 않는 문구로 안내한다.
- 내 작품 스튜디오는 사용자 UID를 query나 body로 보내지 않는다. 서버가 JWT UID로 본인 범위를 정하고
  삭제글·공지는 제외하되 공개·비공개 작품은 함께 반환한다. 비공개 작품 상세와 댓글도 같은 인증 세션으로
  조회하며, 응답 게시글 UID를 다시 확인한다. 썸네일은 설정된 API와 같은 origin의 로컬 업로드 경로만
  해석한다.
- 인증 요청은 설정된 API 범위로만 전달한다. 동시에 여러 요청이 401이면 refresh를 합치고 저장한
  새 쌍으로 한 번 재시도한다. 로그아웃·만료 이후의 요청과 응답은 이전 계정 상태를 복원하지 않는다.
- 좋아요 처리 중 중복 탭을 막고 서버 성공 뒤 하트·숫자를 갱신한다. 상세·피드는 세션 내 수치를
  공유한다. 응답 유실·권한 오류 등 실패 시 숫자를 성공으로 바꾸지 않으며 다음 조작 전에 상태를
  다시 조회한다. 로그인 시트를 닫았다고 자동으로 좋아요를 전송하지 않는다.

## 댓글 작성과 답글

- 기존 `POST /comment/write` form의 `boardUid`, `postUid`, `content`를 사용한다.
  답글은 `POST /comment/reply`에 실제 대상 댓글의 `replyTargetUid`를 추가한다.
  작성자 UID·권한은 서버가 JWT에서 확인한다.
- Android와 같이 양끝 공백을 제거한 뒤 UTF-16 길이 10 이상인 내용을 전송한다. 서버의 내용 정제,
  작성 권한·차단 계정·게시글/댓글 범위 검증은 그대로 적용된다.
- 양수 댓글 UID의 성공 응답 이후에만 초안을 비우고 목록과 피드/상세 댓글 수에 반영한다.
  목록 재조회 실패나 페이지 이동으로 아직 내려오지 않은 새 댓글은 화면에서 유지하며 UID로 중복을 제거한다.
- 전송 중 입력·대상 변경·중복 등록을 막는다. 서버 거부 시 초안과 답글 대상을 유지한다.
  네트워크 오류나 응답 해석 실패는 자동 재전송하지 않고, 목록에서 등록 여부를 확인한 뒤 명시적으로
  재시도할 수 있다. 초안은 현재 상세 화면의 메모리에만 있으며 계정 변경 때 지운다.
- 로그인 자체로 댓글을 전송하지 않는다. 삭제된 댓글에는 답글 버튼을 표시하지 않는다.
- 로그인하면 댓글 목록을 Bearer token으로 다시 읽어 개인별 `liked`를 확인한다. 확인된 상태에서만
  `PATCH /comment/like`에 `boardUid`, `commentUid`, `liked`를 보내며 사용자 UID는 서버가 JWT에서
  가져온다. 성공 응답 뒤 하트·숫자를 갱신하고, 결과 유실 시 목록 재조회 전에는 다시 토글하지 않는다.
  로그아웃·계정 변경 시 이전 계정의 채워진 하트를 즉시 지운다.

## 본인 댓글 수정과 삭제

- 댓글 작성자 UID가 현재 로그인 계정 UID와 같을 때만 좋아요 옆에 44pt 이상의 `수정`·`삭제` 버튼을
  표시한다. 서버도 JWT의 사용자 UID로 작성자 또는 관리자 권한을 다시 검사하며 클라이언트는 사용자
  UID를 보내지 않는다.
- 수정은 기존 `PATCH /comment/modify` JSON의 `boardUid`, `postUid`, `modifyTargetUid`, `content`를
  사용한다. Android와 같이 양끝 공백을 제거한 UTF-16 길이 2 이상을 요구하고 `&`, `<`, `>`, 큰따옴표,
  작은따옴표를 HTML 문자 참조로 바꿔 보낸다. 성공한 뒤에만 목록 내용을 바꾸며 실패하면 편집 초안을
  유지한다.
- 삭제는 기존 `DELETE /comment/remove`의 `boardUid`, `removeTargetUid` query를 사용한다. 답글이 있는
  원댓글은 서버 규칙대로 `삭제된 댓글입니다.` 자리를 남기고 답글과 댓글 수를 유지한다. 답글이 없거나
  답글 자체를 지우면 목록과 피드·상세 댓글 수에서 하나를 뺀다.
- 삭제 결과를 알 수 없는 통신 오류는 자동 재전송하지 않는다. 댓글 목록을 새로 읽어 상태를 확인한 뒤에만
  다시 삭제할 수 있으며, 로그아웃·계정 변경 뒤 늦게 도착한 수정·삭제 응답은 반영하지 않는다.

## 실기기 QA

피드 우상단 로그인 아이콘 → 기존 이메일 로그인 → 내 공개 프로필 → 앱 종료·재실행 → 계정 복원 →
로그아웃을 확인한다. 로그인 실패·통신 단절 시 기존 사진 감상이 유지되는지도 확인한다.
실제 계정 비밀번호는 제품 소유자가 iPhone에서 직접 입력한다.

Google QA: 비로그인 계정 시트 → Google 버튼 → 계정 선택 → 기존 Android Google 계정으로 로그인 →
피드 프로필 사진 확인 → 앱 종료·재실행 후 세션 복원 → 로그아웃을 확인한다. 취소했을 때 오류 문구가
남지 않는지, 다른 audience의 token과 미인증 이메일이 거부되는지도 확인한다.

Apple QA: 비로그인 계정 시트 → Apple 기본 로그인 버튼 → 실제 Apple ID 인증 → 피드 프로필 사진 →
앱 종료·재실행 후 세션 복원을 확인한다. 기존 이메일 계정과 같은 이메일이면 자동 병합 안내가 나오는지,
이메일 또는 Google로 로그인한 뒤 내 계정의 Apple 계정 섹션에서 연결할 수 있는지도 확인한다. 연결된
Apple ID로 로그아웃 후 다시 로그인하고, 인증 취소 시 오류 문구가 남지 않는지 확인한다. GOAPI에는
Debug·Release bundle ID를 `OAUTH_APPLE_CLIENT_IDS`로 설정하고, 최초 반영 전에 `./bin/goapi install`로
OAuth identity·nonce 테이블을 생성해야 한다. migration을 이미 적용한 뒤 진단용 runtime만 교체할 때는
`install`을 다시 실행하지 않는다. 실패 시 버튼 아래 안내와 서버의 `apple oauth: identity token
verification failed` 로그를 함께 확인한다.

계정 삭제 QA: 이메일 또는 Google 계정은 내 계정 → 계정 및 데이터 삭제 → 정확한 `DELETE` 입력 → 최종
경고 → 삭제 완료와 로그아웃 상태를 확인한다. Apple 연결 계정은 같은 화면에서 Apple 기본 버튼으로 새로
인증한 뒤 최종 경고를 확인한다. 인증 취소·네트워크 단절·Apple token 폐기 실패 때 계정과 로그인 상태가
유지되는지, 성공 뒤 재로그인이 새 Apple 승인 흐름을 표시하는지도 확인한다.

이메일 가입 QA: 비로그인 계정 시트에서 위로 스크롤 → 이메일로 회원가입 → 사용하지 않은 이메일·이름·
규칙에 맞는 비밀번호 입력 → 약관 동의 → 계정 만들기 → 받은 6자리 코드 입력 → 가입 완료 → 로그인으로
돌아가기를 확인한다. 로그인 이메일이 자동으로 채워지는지와 만든 계정의 로그인·재실행 세션 복원도
확인한다. 메일을 받지 못하면 재발송은 잠시 기다린 뒤 한 번만 시도하고, 운영 로그와 메일 공급자 상태를
함께 확인한다.

비밀번호 재설정 QA: 비로그인 계정 시트 → 비밀번호 재설정 → 로그인 칸의 이메일이 이어지는지 확인 →
재설정 메일 보내기 → 계정 등록 여부를 단정하지 않는 동일 완료 안내 확인 → 실제 메일의 링크로 이동 →
10분 안에 새 비밀번호 설정 → 같은 링크의 재사용 거부 → 새 비밀번호 로그인을 확인한다. 등록되지 않은
이메일도 앱 화면만으로 구분되지 않아야 한다.

내 작품 스튜디오 QA: 로그인 → 계정 화면 → 내 작품 스튜디오 → 작품·사진·받은 좋아요 집계 확인 →
최신순·조회순·좋아요순·댓글순 전환 → 목록 끝에서 다음 페이지 확인 → 공개 작품과 잠금 표시된 비공개
작품 상세 진입 → 뒤로 가기 → 사진 업로드 진입과 업로드 완료 뒤 목록 갱신을 확인한다. 네트워크를 끊으면
기존 목록이 유지되고 재시도가 표시되는지도 확인한다.

댓글 QA: 사진 상세 → 댓글 영역 → 10자 이상 입력 시 길이 안내가 사라지는지 확인 → 등록 → 목록·피드
댓글 수 확인 → 댓글의 답글 버튼 → 대상 이름 확인 → 답글 등록 → 댓글 좋아요·취소를 확인한다. 본인
댓글 아래 좋아요 옆 수정 버튼으로 편집하고, 답글이 달린 원댓글 삭제 시 자리와 답글이 유지되는지 확인한다. 답글을
삭제했을 때 목록과 피드 댓글 수가 함께 줄어드는지도 확인한다.
네트워크를 끊었을 때 초안이 유지되는지, 결과 확인 안내가 표시되는지도 확인한다. 운영 댓글 작성과
좋아요는 제품 소유자가 직접 수행한다.
