# Flan의 RisuAI·SillyTavern 호환성 점검

2027년 1월 2일 · Flan **1.0.4+82** · [6b337d2](https://github.com/pudding-studio/flan/commit/6b337d2c191b3ecf76a0551aa6326e0565fcb9ee)

> 이 문서는 수정 전 버전의 점검 기록이다. 수정한 범위와 이전 방법은 [호환성 작업 체크리스트](COMPATIBILITY_CHECKLIST.md)에서 확인할 수 있다.

## 먼저 알아둘 점

**수정한 PNG 카드를 공유하기 전에 원본을 따로 보관하고, 내보낸 파일의 이전 정보가 제거됐는지 확인해야 한다.** 원본 표지의 바이트가 유지되면 옛 이름과 본문이 새 파일에 함께 남았다. 이름이 새 값으로 보이는 경우에도 이전 본문이 파일에 남을 수 있다. 원본을 Flan에서 내보낸 파일로 덮어쓰지 않는 편이 좋다.

| 하려는 일 | 확인한 결과 | 관련 항목 |
|---|---|---|
| 리스렐름 카드로 대화하기 | 내장 이미지와 일부 버튼은 작동한다. 로어북 조건, 출력 규칙, 변수 갱신은 달라질 수 있다. | 상 6–8, 중 2–7 |
| 실리태번 프리셋으로 대화하기 | 공식 기본 프리셋으로 이름은 전달됐지만 캐릭터 설명과 페르소나 본문은 빠졌다. | 상 3–5 |
| RisuAI 프리셋으로 대화하기 | 추출한 설정값의 단위가 달라진 채로 모델 요청까지 전달됐다. | 상 2 |
| 수정한 카드를 다른 앱에서 다시 열기 | PNG에 이전 정보가 남거나 독립 필드, 활성 조건, 확장 데이터가 유실된다. | 상 1, 6–8 |
| 기존 대화·월드 정보 옮기기 | 대화 형식은 양쪽 모두 직접 호환되지 않았다. 독립 로어북은 RisuAI와 실리태번의 결과가 달랐다. | 중 1, 9 |

## 검증 범위

- [RisuAI main 2026.12.244](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/storage/database.svelte.ts#L26)과 [SillyTavern release 1.20.2](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/package.json) 소스를 각각 `c39132e`, `ee4bd4f`에 고정했다. [캐릭터 카드 V2 규격](https://github.com/malfoyslastname/character-card-spec-v2/blob/main/spec_v2.md)과 [V3 규격](https://github.com/kwaroran/character-card-spec-v3/blob/main/SPEC_V3.md)도 함께 확인했다.
- 별도 Flan 사본과 임시 SQLite DB에서 **기존 관련 테스트 183개**가 통과했다. 호환성 진단 14개는 실제 결과를 기록하는 실험이다. 14개 모두 실행을 마쳤고 다시 실행해 같은 관측값을 얻었다. 실리태번의 공식 카드 검사기도 별도로 실행했다.
- **재현**은 파일·위젯·DB·요청 중 해당 경로를 실행한 결과다. **코드 확인**은 원본 구현과 Flan 소스를 비교한 결과다. 외부 앱의 화면 전체, 사용자 소장 카드, 실제 모델 서버, 모든 기기에서의 동작은 검사하지 않았다. 요청은 로컬 모의 서버 응답으로 확인했다.
- 위험도 **상**은 정보 유실, 의도하지 않은 전송, 핵심 지시문·이력 변경을 우선했다. **중**은 특정 형식·옵션을 쓰는 경우의 실패나 기능 차이, **하**는 메타데이터·구버전 지원을 기준으로 했다. 순위는 발생 빈도 통계가 아니다.

## 상 · 우선 고칠 호환성 문제

### 1. 수정한 PNG에 이전 카드가 남는다 · 재현

8×8 PNG에 이름 `Old`와 이전 설명을 넣고 가져와 DB에서 이름을 `New`로, 설명도 새 값으로 바꿨다. 수정된 DB를 다시 읽어 PNG로 내보냈다.

| 입력 → 출력 | 파일 속 V2 정보 수 | V3 정보 수 | Flan으로 다시 읽은 결과 |
|---|---:|---:|---|
| V2 → V2 | 2 | 0 | Old |
| V2 → V3 | 2 | 1 | New. 이전 V2 정보도 남음 |
| V3 → V2 | 2 | 1 | Old. V3로 다시 인식 |
| V3 → V3 | 2 | 2 | Old |

[표지 처리](../lib/utils/character_exporter.dart#L301)와 [PNG 변환](../lib/utils/character_card_parser.dart#L690)이 원본 PNG 바이트를 그대로 쓸 때 [새 메타데이터를 추가](../lib/utils/character_card_parser.dart#L738)한다. [Flan](../lib/utils/character_card_parser.dart#L18)과 [실리태번](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/src/character-card-parser.js#L17-L74)은 V3를 우선하고 같은 키에서는 첫 항목을 읽는다. 모바일에서 표지를 WebP로 재인코딩하면 이 조건이 달라진다.

**완료 기준**은 이전 `chara`·`ccv3`를 제거한 뒤 V2는 한 개, V3는 호환용 V2를 포함해 키별 한 개만 기록하는 것이다. 원본의 에셋 청크와 내장 PNG까지 검사해 삭제한 본문이 재포함되지 않아야 한다.

### 2. RisuAI의 온도와 페널티 값이 100배로 전송된다 · 재현

[RisuAI 기본 프리셋](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/storage/database.svelte.ts#L2099-L2108)과 같은 값을 가져와 Flan의 Gemini 요청 본문을 가로채 확인했다.

| 설정 | 저장값 | RisuAI 요청값 | Flan 요청값 |
|---|---:|---:|---:|
| temperature | 80 | 0.8 | 80 |
| frequencyPenalty | 70 | 0.7 | 70 |
| PresensePenalty | 70 | 0.7 | 70 |
| top_p 대조값 | 0.9 | 0.9 | 0.9 |

[RisuAI의 요청 변환](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/process/request/shared.ts#L289-L351)은 세 값만 100으로 나누고 `-1000`은 전송에서 제외한다. [Flan 변환기](../lib/utils/risu_preset_converter.dart#L63)와 [요청 생성기](../lib/services/ai_service.dart#L501)는 숫자를 그대로 전달한다. `-1000`도 변환 결과에 남았다. 모델이 요청을 거부할 수 있으며 실제 서버 오류까지 확인한 것은 아니다.

**완료 기준**은 출처와 필드별 단위를 구분하고 미지정 값은 생략하는 것이다. 이미 소수 단위인 실리태번·Flan 설정과 사용자가 직접 고친 값은 유지한다.

### 3. 실리태번 공식 기본 프리셋에서 캐릭터 본문이 빠진다 · 재현

[공식 Default.json](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/default/content/presets/openai/Default.json#L52-L130)의 12개 정의에서 Flan에 남은 항목은 기본 지시문, 비활성 보강 지시문, 채팅 이력 3개였다. 원본의 빈 항목도 있어 개수만으로 판단하지 않고 최종 요청을 검사했다.

| 테스트 카드에 넣은 정보 | 실제 요청 |
|---|---|
| 캐릭터 이름, 유저 이름, 첫 인사말, 현재 입력 | 포함 |
| 캐릭터 설명, 성격, 상황, 예시 대화, 페르소나 본문, 활성 로어북 | 누락 |

[실리태번은 해당 위치에 현재 카드 내용을 넣는다](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/scripts/openai.js#L1371-L1397). [Flan 변환기](../lib/utils/silly_tavern_preset_converter.dart#L80)는 `marker: true`를 건너뛰고 채팅 이력만 따로 생성한다. [시스템 프롬프트 조립](../lib/utils/prompt_builder.dart#L62)에서도 빠진 정보를 복구하지 못했다.

**완료 기준**은 각 표시를 동적 항목으로 변환해 활성 상태와 순서를 유지하는 것이다. 같은 프리셋에서 캐릭터·페르소나를 바꿔도 해당 내용이 한 번씩 들어가야 한다.

### 4. 실리태번의 대화 중간 삽입을 쓰면 이력이 중복되고 지시문 위치가 바뀐다 · 재현

과거 메시지 6개와 막 저장한 새 입력을 준비하고 깊이 1·3에 시스템 지시문을 배치했다. 요청에 과거 메시지가 **1, 2, 3, 4, 5, 6, 2, 3, 4, 5, 6** 순서로 들어갔다. 기존 6개 중 5개가 두 번 포함됐고 두 지시문은 모두 앞쪽 시스템 본문으로 이동했다.

[Flan의 변환](../lib/utils/silly_tavern_preset_converter.dart#L170)은 전체 이력과 최대 깊이만큼의 최근 이력을 함께 만든다. [최근 이력 조회](../lib/database/database_helper.dart#L3177)는 개수에 2를 곱한다. [요청 조립](../lib/services/chat_api_data_builder.dart#L605)에서 구간이 겹치고 시스템 항목은 별도로 합쳐진다. [실리태번은 깊이별로 삽입 위치를 계산한다](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/scripts/openai.js#L820-L876).

**완료 기준**은 한 번 구성한 메시지 목록에 깊이·역할·순서별 지시문을 배치하고, 중복이 없으며 토큰 계산과 실제 요청이 일치하는 것이다.

### 5. 사용하지 않는 실리태번 지시문도 전송된다 · 재현

일반 전송에서 `prompt_order`에 없는 항목과 이어쓰기 전용 `injection_trigger: ["continue"]` 항목이 모두 요청에 포함됐다. 별도 실험에서는 `100001` 순서보다 긴 다른 순서가 선택돼 반대 지시문이 켜졌다.

[실리태번 전역 순서](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/scripts/openai.js#L699-L704)는 `100001`을 사용하고 [현재 순서와 생성 종류](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/scripts/PromptManager.js#L1516-L1553)를 확인한다. Flan은 [가장 긴 목록](../lib/utils/silly_tavern_preset_converter.dart#L262)을 고르고 [목록 밖 항목을 기본 활성화](../lib/utils/silly_tavern_preset_converter.dart#L96)할 수 있다.

**완료 기준**은 선택한 순서와 생성 종류를 따르고, 지원하지 않는 조건을 가져오기 전에 알려 주는 것이다. 실행할 수 없는 지시문도 다시 편집할 수 있도록 원문을 보관한다.

### 6. 캐릭터 설정이 설명 한 곳으로 합쳐지고 다시 분리되지 않는다 · 재현

카드의 `personality`, `scenario`, `mes_example`, `system_prompt`, `post_history_instructions`가 [가져오기](../lib/utils/character_card_parser.dart#L207)에서 태그가 붙은 설명으로 합쳐졌다. [내보내기](../lib/utils/character_card_parser.dart#L535)에서 다섯 필드가 모두 빈 문자열이었다. 문구는 설명 안에 남지만 전용 위치·역할과 원래의 설정을 덮어쓰는 동작은 사라진다. 카드 시스템 지시문을 끄더라도 설명을 통째로 보내는 프리셋에는 해당 문구가 포함될 수 있다.

가져온 카드로 `{{personality}}`, `{{scenario}}`, `{{exampledialogue}}`를 따로 요청했을 때도 세 값이 비었다. [Flan CBS](../lib/utils/cbs/cbs_functions.dart#L218)와 [상황값 연결](../lib/services/chat_api_data_builder.dart#L221)을 [RisuAI 필드 처리](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/cbs.ts#L239-L296), [원본 지시문 대체](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/process/index.svelte.ts#L414-L442), [실리태번의 조건부 대체](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/scripts/openai.js#L1498-L1518)와 비교했다.

**완료 기준**은 필드를 분리해 저장하고 사용자가 허용한 위치에만 적용하는 것이다. 기존 Flan 설명에 우연히 같은 태그가 있어도 자동으로 잘라내지 않는다.

### 7. 비활성·조건부 로어북이 전송되거나 필요한 설정이 빠진다 · 재현

카드에 6개 항목을 넣고 요약을 끈 뒤 `cat`만 입력했다. [카드 파서](../lib/utils/character_card_parser.dart#L300)와 [선택 로직](../lib/utils/character_book_lore.dart#L6)을 거쳐 RisuAI 형식의 로어북 항목에 들어간 본문을 확인했다.

| 설정 | 기대 동작 | 실제 요청 |
|---|---|---|
| 활성 상태, 항상 사용 | 포함 | 포함 |
| `enabled=false`와 `constant=true` | 실리태번 기준 제외 | 포함 |
| 기본 키 cat, 필수 보조 키 gold | gold가 없어 제외 | 포함 |
| 대소문자 구분, 키 Cat | 소문자 cat과 불일치 | 포함 |
| 정규식 `/ca[t]/i` | RisuAI 정규식 조건 충족 | 누락 |
| 재귀 검색을 켜고 첫 항목 본문과 연결 | 첫 항목을 통해 활성화 | 누락 |

Flan은 최근 4개 메시지와 현재 입력에 대소문자를 무시한 부분 일치를 적용한다. 카드별 탐색 깊이, 별도 토큰 예산, 재귀, 위치·역할, 확률과 유지 턴이 원본대로 적용되지 않는다. 참고로 Flan의 항목 정렬과 기본·보조 키 판정 자체는 존재한다. **독립 파일의 배열 경로**는 보조 키를 읽지만 **카드에 포함된 경로**가 이를 버린다. [RisuAI 로어북](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/process/lorebook.svelte.ts#L84-L162) · [실리태번 카드 변환](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/scripts/world-info.js#L5859-L5898) · [World Info 동작](https://docs.sillytavern.app/usage/core-concepts/worldinfo/)

**완료 기준**은 같은 옵션의 카드 내장 항목과 독립 파일이 같은 결과를 내며, 비활성 항목이 항상 제외되는 것이다. 서로 다른 앱의 탐색·삽입 규칙은 출처별로 검증한다.

### 8. 로어북 포함 V2 카드가 검사에 실패하고 V3의 상시 항목이 꺼진다 · 재현

- [Flan의 V2 내보내기](../lib/utils/character_card_parser.dart#L548)는 각 항목의 `extensions`는 쓰지만 책 자체의 `extensions`를 누락한다. [SillyTavern 공식 검사기](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/src/validator/TavernCardValidator.js#L124-L140)에서 책이 없는 카드는 통과했고 책이 있는 카드는 `data.character_book.extensions`에서 실패했다. 같은 파일에 빈 객체만 채우면 통과했다. 검사기는 [일부 편집 경로](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/src/endpoints/characters.js#L1364-L1369)에 쓰인다. 모든 가져오기가 실패한다는 의미는 아니다.
- [V3 내보내기](../lib/utils/character_card_parser.dart#L597)는 `constant`와 `use_regex`를 모두 `false`로 고정한다. 키 없이 항상 적용되던 항목이 재가져오기 뒤 한 번도 선택되지 않았다. V2에서도 상시 여부와 보조 키가 보존되지 않는다.

**완료 기준**은 파일을 다시 읽었을 때 활성 상태·키·정규식·확장 필드가 유지되고, 로어북 유무와 무관하게 대상 버전 검사기를 통과하는 것이다.

## 중 · 특정 파일과 사용 방식에서 달라지는 부분

| 번호 | 현상과 근거 | 수정 후 확인할 기준 |
|---|---|---|
| 1 | **실리태번 독립 World Info 가져오기 실패 · 재현.** [원본 내보내기](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/scripts/world-info.js#L2684-L2689)의 `entries`는 ID별 객체가 될 수 있다. [Flan 화면](../lib/screens/character/tabs/character_book_tab.dart#L125)은 배열을 요구해 형 변환 오류가 났다. 항목의 `key/keysecondary/disable`도 `keys/secondary_keys/enabled`와 다르다. RisuAI `data` 배열과 카드식 `entries` 배열은 각각 1건 성공했다. | 배열·객체를 모두 읽고 비활성 여부, 보조 키, 순서, ID를 확인한다. [독립 내보내기](../lib/screens/character/tabs/character_book_tab.dart#L305)에서 모든 ID를 0으로 쓰는 문제도 해결한다. |
| 2 | **RisuAI 이력 범위와 삽입 위치 · 재현.** [원본](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/process/index.svelte.ts#L1427-L1452)의 메시지 범위 `[0,2)`와 마지막 1개를 조합했다. [Flan](../lib/utils/risu_preset_converter.dart#L548)은 앞 구간에 이력 6개 전부, 뒤 구간에 직전 답변과 새 입력을 넣어 직전 답변을 중복했다. [위치 표시](../lib/utils/risu_preset_converter.dart#L590) `{{position::top}}`도 제거됐다. | 메시지 단위로 양수·음수 구간과 새 입력을 계산한다. [이름 있는 삽입 위치](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/process/index.svelte.ts#L505-L533)에 연결된 내용이 그 자리로 들어가는지 확인한다. |
| 3 | **첫 인사말 역할 · 재현.** [Flan](../lib/utils/prompt_builder.dart#L140)은 첫 전송에서 날짜, 캐릭터 인사말, 유저 입력을 `user` 한 건으로 보냈다. [RisuAI](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/process/index.svelte.ts#L883-L900)와 [실리태번](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/script.js#L8098-L8110)은 기본적으로 인사말을 캐릭터 발화로 둔다. | 외부 프리셋에서 인사말을 별도 캐릭터 발화로 유지한다. 이력이 비는 상황에서 첫인사가 중복되지 않아야 한다. |
| 4 | **실리태번 매크로 · 재현.** [공식 매크로](https://docs.sillytavern.app/usage/core-concepts/macros/) 중 `{{.x}}`, `{{mesExamples}}`, `{{charPrompt}}`, `{{if 1}}…{{/if}}`가 요청에 그대로 남았다. 기본값 x=ok에서 `setvar`로 7을 쓰고 읽으면 ok였다. [Flan](../lib/utils/prompt_builder.dart#L565)은 조립 중 변수 쓰기를 막는다. 이름과 페르소나 본문 치환은 동작했다. | 미해석 문법을 미리 보여주고 실제 전송·재생성·미리보기별로 상태가 언제 바뀌는지 검증한다. |
| 5 | **RisuAI 모듈·트리거·정규식 · 재현.** `module.risum`에만 넣은 로어북 1개가 0개로 줄었다. 입력·출력·요청·표시 정규식 4종 중 `editdisplay`만 남았고 `v2SetVar`도 빠졌다. [원본 모듈 처리](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/characterCards.ts#L160-L175) · [Flan 모듈 읽기](../lib/utils/character_importer.dart#L138) · [효과 선별](../lib/utils/risu_display.dart#L63) | 모듈의 로어북과 카드 본문의 우선순위를 정하고 [처리 단계](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/process/scripts.ts#L18)별 규칙을 구분한다. 미지원 효과는 비활성으로 보관하고 알린다. |
| 6 | **실리태번 카드 전용 규칙 · 재현.** [깊이 지시문](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/script.js#L4674-L4678) `depth_prompt`, [카드별 정규식](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/scripts/extensions/regex/engine.js#L110-L125) `regex_scripts`와 임의 확장이 재내보내기에서 사라졌다. [Flan](../lib/utils/character_card_parser.dart#L177)은 이 경로에서 `risuai`를 중심으로 읽는다. | 확장 원문은 유지하고 정규식 적용은 사용자가 허용한 범위로 한정한다. [UI 전용과 요청 전용](https://docs.sillytavern.app/extensions/regex/)을 구분한다. |
| 7 | **표지·배경·사용자 이미지 · 재현.** 표지 2개의 CHARX에 `main` 아이콘 없이 원래 이름만 남았다. [RisuAI](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/characterCards.ts#L944-L958)는 `icon/main`을 찾고 [실리태번](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/src/charx.js#L202-L210)은 첫 이미지로 대체할 수 있다. V3의 `background`와 `user_icon`은 [일반 에셋으로 바뀌었고](../lib/utils/character_card_parser.dart#L364), V2 PNG에는 추가 이미지·표정 목록이 없었다. | [V3 규격](https://github.com/kwaroran/character-card-spec-v3/blob/main/SPEC_V3.md#assets)에 따라 대표 표지 하나를 지정하고 원래 종류·참조 이름을 유지한다. V2에서 유실되는 종류는 미리 안내한다. |
| 8 | **빈 프리셋이 정상 저장됨 · 재현.** 실리태번의 [Context Default](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/default/content/presets/context/Default.json)와 [Instruct ChatML](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/default/content/presets/instruct/ChatML.json)을 [메인 프롬프트 가져오기 로직](../lib/screens/settings/chat_prompt_screen.dart#L278)에 넣자 이름만 있고 항목 0개인 프리셋이 DB에 저장됐다. | Chat Completion과 다른 형식임을 표시한다. 변환할 내용이 없으면 저장 전에 경고한다. |
| 9 | **기존 대화 이전 · 재현.** [실리태번 JSONL](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/src/endpoints/chats.js#L230-L265)은 선택 확장자부터 다르고, JSON으로 이름만 바꿔도 실패했다. [RisuAI의 risuChat v2 JSON](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/characters.ts#L220-L234)도 실패했다. [Flan 가져오기](../lib/utils/chat_room_importer.dart#L88)는 `flan_chatroom_v1`을 확인한다. | 화자·시점·시스템 메시지·첫 인사·대체 답변과 선택 번호를 미리 보여준다. 변환할 수 없는 부가 정보는 원문과 함께 남긴다. |
| 10 | **잘못된 항목 하나로 전체 로어북 누락 · 재현.** 두 항목 중 하나의 순서를 숫자 대신 문자열로 넣으면 [목록 단위 예외 처리](../lib/utils/character_card_parser.dart#L300)로 정상 항목까지 사라졌다. 비표준 입력으로 확인한 복구 문제다. | 정상 항목을 유지하고 실패한 항목 번호와 사유를 표시한다. |

## 하 · 메타데이터와 이전 버전

- **제작 정보와 그룹 인사말 · 재현.** [V3에서 다시 내보내기](../lib/utils/character_card_parser.dart#L560) 후 제작자·캐릭터 버전은 빈 값이 됐다. [그룹 전용 인사말](../lib/utils/character_card_parser.dart#L276)은 일반 대체 인사말에 합쳐졌다. 전용 그룹 기능이 없어도 구분과 원문은 보존할 수 있다.
- **이전 세대 파일 · 재현 및 코드 확인.** 실리태번의 [V1 판정](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/src/validator/TavernCardValidator.js#L51-L65)을 통과한 6필드 JSON이 [Flan](../lib/utils/character_importer.dart#L117)에서 거부됐다. [RisuAI](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/storage/database.svelte.ts#L2465-L2482)는 `.risupreset`과 `.risup`을 구분한다. [Flan](../lib/screens/settings/chat_prompt_screen.dart#L278)은 `.risup`만 바이너리로 읽는다. 구형 바이너리 실물은 검사하지 않았다.

## 추가로 빠진 기능과 유지할 경계

| 영역 | 확인 범위와 권장 방향 |
|---|---|
| 프리셋 왕복 | [Flan 프롬프트 내보내기](../lib/screens/settings/chat_prompt_screen.dart#L236)는 자체 형식을 만든다. 두 앱에서 다시 편집할 수 있게 원본 프리셋과 변경 내용을 분리해 보존하고, 대상 앱별 내보내기와 변환 손실 미리보기를 제공하는 것이 좋다. |
| 독립 모듈 관리 | [RisuAI 모듈](https://github.com/kwaroran/Risuai/blob/c39132e74800087086718516d1dd130a71b0fd5b/src/ts/process/modules.ts#L37-L61)은 모듈용 CHARX와 구형 RISUM 형태가 있다. Flan에는 여러 방에서 독립 모듈을 선택하고 적용 순서·활성 상태를 관리하는 경로가 확인되지 않았다. |
| 페르소나와 여러 화자 | [실리태번 페르소나 백업](https://github.com/SillyTavern/SillyTavern/blob/ee4bd4fd7bcafc58e35bbad0df2af8b8498859e4/public/scripts/personas.js#L1778-L1803)을 직접 옮기는 경로가 보이지 않는다. [Flan 채팅방](../lib/models/chat/chat_room.dart#L6)은 주 캐릭터 하나를 연결한다. 여러 화자·대체 답변까지 옮기려면 화자 ID와 현재 선택 상태를 보존해야 한다. |
| 외부 동작과 표시 | [현재 에셋 지원 범위](RISU_ASSET_CHECKLIST.md)는 오프라인 자산과 제한된 효과를 대상으로 한다. 외부 URL 자동 접속, 임의 JavaScript·Lua 실행, 전체 브라우저 DOM, 복잡한 CSS나 실리태번의 자동화 명령까지 동일하게 작동한다고 볼 수 없다. 미지원 동작을 기본 차단한 상태에서 지원 목록과 누락 사유를 보여주는 방식을 권한다. |

## 수정 순서 제안

1. **원본을 먼저 보호한다.** 상 1·6·8과 중 6·7·10을 묶어 PNG 정리, 필드·확장 보존, 부분 실패 보고를 처리한다. 기존 카드에서 이미 사라진 값은 원본 없이 복구하기 어렵다.
2. **전송 직전에 확인한다.** 상 2–5와 중 2–4를 대상으로 전송 미리보기에서 실제 역할, 삽입 순서, 중복 횟수, 적용된 파라미터를 비교한다. 온도·페널티 단위 수정은 독립적으로 적용할 수 있다.
3. **로어북을 통합한다.** 상 7과 중 1·5를 같은 입력 데이터로 검사한다. 항목마다 포함·제외된 이유와 어떤 키가 일치했는지 확인할 수 있게 한다.
4. **이전 경로를 넓힌다.** 중 8·9와 독립 모듈·페르소나 가져오기를 추가한다. 전용 형식을 모르면 빈 프리셋을 만들기 전에 멈춘다.

### 다음 검증에 쓸 기준

- 같은 원본을 가져와 이름만 바꿔 다시 내보냈을 때, 의도한 필드만 달라지고 삭제한 내용은 파일에서 사라져야 한다.
- 기본 프리셋, 조건부 프리셋, 깊이 삽입 프리셋에 동일한 대화를 넣어 전송 직전의 화자·항목·순서·숫자를 비교한다. 모델의 답변 문구는 판정 기준에서 제외한다.
- 실제 제작자 카드와 모바일·웹의 이미지 재인코딩, 파일 선택, 대형 CHARX 메모리 한도는 추가 검증 대상으로 남는다. 이미지 재인코딩 여부가 다른 기기에서 각각 PNG 결과를 확인해야 한다.
