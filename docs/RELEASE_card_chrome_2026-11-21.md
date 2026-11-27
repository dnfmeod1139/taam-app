# 카드 결제 크롬 마무리 출시 · 되돌리기 절차 (2026-11-21)

> 출시 후보 `rel/card-chrome`(main dd19031 — 티켓 숨기기까지 합침 + 1단계 웹·서버 + 2단계 앱 1.04). 웹 빌드 `2026.11.27-b`.
> ⚠ 2026-11-27 출시 검토 3차(R3-COMBO-STALE-01 · R3-DEPLOY-01/02): 후보가 41c9949 에서 갈라진 채 main 이 티켓 숨기기(dd19031 · 빌드 `2026.11.27-a`)로 나아가
>   ① `supabase/` 통째 덮어쓰기가 toss-package-pay 의 숨김 거절 코드를 되돌리고 · ② 머지가 index.html 에서 충돌하고 · 빌드 번호가 라이브와 같아 확인이 안 됐다.
>   → 후보에 origin/main(dd19031)을 합쳤고(두 충돌 모두 양쪽 유지) · 빌드를 `2026.11.27-b` 로 올렸고 · ① 은 카드 결제 파일만 옮긴다(아래).
> 신고: 「예치금 부족 → 카드 → 카카오페이가 크롬에서 열리고, 카카오톡에서 돌아오면 결제도 안 되고 홀드가 풀린다 · 크롬은 로그인이 없다」.
> 이 문서는 **올리는 순서**와 **문제가 생겼을 때 되돌리는 순서**만 적는다(출시 검토 DEPLOY-ORD-01 · RB-01 · RB-02).

---

## 1. 올리는 순서 — 두 번에 나눠 main 에 넣는다

한 번의 main 푸시에서는 Vercel(새 index.html)과 Supabase(SQL → Edge 4개)가 **서로 기다리지 않고** 돈다.
`deploy.yml` 에는 Supabase 결과를 기다리는 고리가 없고, Vercel Git 연동은 main 을 따로 빌드한다.
그래서 SQL 이 ❌ 로 멈추면 Edge 는 건너뛰는데 새 웹은 그대로 나간다(크롬 결제 완료 화면이 없는 toss-return 을 부름 ·
앱은 「크롬에서 마치면 반영」이라 하는데 서버는 5분에 홀드를 푼다). 돈은 새지 않지만 고친 것이 반쪽만 들어간다.

### ① supabase/ 만 먼저 (SQL · Edge)

```bash
git checkout main && git pull
# 0) 후보가 지금 main 을 품고 있는지 — 실패하면 멈추고 후보에 main 을 먼저 합친다(main 이 또 움직였다)
git merge-base --is-ancestor origin/main rel/card-chrome && echo OK-후보가-main-을-품음
# 1) 카드 결제 파일만 옮긴다 — supabase/ 통째로 덮지 않는다(main 의 더 새 파일 · 예: toss-package-pay 숨김 거절 코드를 되돌린다)
git checkout rel/card-chrome -- \
  supabase/functions/toss-confirm supabase/functions/toss-order supabase/functions/toss-return supabase/functions/send-push \
  supabase/config.toml supabase/migrations/20261116_card_hold_keep.sql
# 2) 바뀐 것이 이 여섯뿐인지 본다
git diff --cached --stat
git commit -m "카드 결제 크롬 마무리 — 서버(SQL 지킴 E 판 · toss-confirm · toss-order · toss-return · send-push)"
# 3) 푸시 전에 배포 대상이 정확히 넷인지 — 마지막 줄이 list=send-push toss-confirm toss-order toss-return 이어야 한다
EV=push BEFORE=$(git rev-parse origin/main) SHA=HEAD bash .github/scripts/supabase_pick.sh | tail -1
git push origin main
```

- `git diff --cached --stat` 에 위 여섯 경로 밖의 파일이 있으면 멈춘다. 특히 `toss-package-pay` 가 보이면 **절대 올리지 않는다**(숨김 거절이 「애매」로 바뀌어 카드 자동 취소가 안 된다).

- 푸시 **전에** 라이브 본문이 저장소 판인지 본다(SQL Editor · 읽기만):
  `select md5(prosrc) from pg_proc where oid = to_regprocedure('public.taam_expire_seat_holds()');`
  → `cc348e93f5ff07e7f97e2e07f8a711d6` 여야 한다. 다르면 마이그레이션이 ❌ 로 멈춘다 — 올리지 말고 본문부터 대조.
- `deploy.yml` 은 `supabase/**` 를 무시하므로 이 푸시는 배포 훅을 걸지 않는다. Vercel Git 연동은 빌드하지만 index.html 이 같아 화면은 안 바뀐다.
  Codemagic iOS 도 안 돈다(changeset 밖).
- 확인 — **Actions 초록불이 아니라 로그로**:
  - ① SQL 잡: `20261116_card_hold_keep.sql` 확인 표 ①~③-3 ✅(③-3 = 알림 중복 막기 표 `taam_card_alert_log`) · `state=ok`
  - ② Edge 잡: `배포 대상` 이 **정확히** `send-push toss-confirm toss-order toss-return` · `Deployed Functions` 도 같은 넷(toss-package-pay 가 끼면 즉시 확인 — main 판을 다시 올린다)
  - 크롬 경로(서버) — 로그인 없이 부른다:
    ```bash
    curl -s -X POST https://edfsmzbcixfnqabrsvut.supabase.co/functions/v1/toss-return \
      -H 'apikey: <publishable key>' -H 'Origin: https://taam-app.vercel.app' -H 'content-type: application/json' \
      -d '{"orderId":"taamtkt_0000000000_x","paymentKey":"xxxxxxxxxxxx","amount":"1"}'
    ```
    → 게이트웨이 401 이 아니라 함수 JSON(`"ver":"tret-2026-11-27f"` · `order_not_found`)이어야 한다(= `verify_jwt=false` 적용).
    같은 요청을 `toss-confirm` 에 보내면 401 이어야 한다(`verify_jwt=true` 그대로).
- ① 이 ❌ 로 멈추면 **② 를 올리지 않는다.**

### ② 그다음 나머지(index.html · native · codemagic · www/error.html)

```bash
git merge-base --is-ancestor origin/main rel/card-chrome && echo OK   # ① 과 같은 확인 — 실패면 후보에 main 을 먼저 합친다
git merge rel/card-chrome    # 또는 PR 머지 — 후보가 main 을 품고 있어 충돌이 없어야 한다
git push origin main
```

- 머지가 충돌하면 **한쪽만 고르지 않는다** — 멈추고 후보에 main 을 다시 합쳐 검토한다. 특히 `openTdPayPopup` 입구(숨긴 회차 `_thHidden` 가드 + 카드 결제 대기·승인 확인 블록 둘 다)와
  `_taamBusyNow` 목록(`'mhidPopup'` · `'tuSchedPop'` · `'tossRetOverlay'` · `'tkPayWaitSheet'` 넷 다)은 양쪽을 다 남겨야 한다.
- Vercel: 그 커밋이 **Production · Ready** 인지 + 시크릿창(창을 전부 닫고 하나만)에서 빌드 번호 `2026.11.27-b`(라이브 티켓 숨기기 판은 `2026.11.27-a` — 같으면 아직 안 닿은 것).
- Codemagic iOS 는 main 푸시로 **TestFlight 까지만** 자동(App Store 제출은 사람이). 안드로이드는 손으로 돌린다(`TAAM Android Play Build`).
  - 각 워크플로 끝 「출시 다음 단계」가 실기기 확인 목록과 `app_version` SQL 을 찍는다 — **스토어에 실제로 나간 뒤에만** 올린다.
  - 앱 1.04 확인 목록에 「카카오톡 승인 뒤 돌아오는 순간 비행기 모드 → 「결제 확인 다시 시도」로 결제 완료」(두 플랫폼)가 있다.

---

## 2. 되돌리기 — 기본은 「웹만」

### 2-1. 웹(index.html)을 되돌린다 — Instant Rollback 을 쓰지 않는다

Vercel Hobby 의 Instant Rollback 은 **바로 앞 production 배포**로만 간다. 이 저장소는 index.html 이 바뀐 main 푸시마다
production 배포가 **두 번**(배포 훅 + Git 연동) 생기고, 문서만 바뀐 푸시(CLAUDE.md 기록)도 production 을 하나 더 만든다.
그래서 「바로 앞」은 같은 코드다 — 눌러도 아무것도 안 바뀐다(대화상자에 그 커밋이 같은 커밋으로 보인다).

**옛 배포를 다시 production 으로 올린다:**

- Vercel → taam-app → Deployments → `dpl_Cn2ni59bXmvAgnGJBMsQV1Wqk9Gb`(커밋 dd19031 · 티켓 숨기기 · 빌드 `2026.11.27-a` — 출시 직전 production) → **Redeploy → Production**
  (또는 CLI `vercel redeploy dpl_Cn2ni59bXmvAgnGJBMsQV1Wqk9Gb --target production` · 하루 100건 한도 1건)
- 확인: 시크릿창(전부 닫고 하나)에서 빌드 `2026.11.27-a`.
- ⚠ **티켓 숨기기 앞(41c9949 · `dpl_EG68…` · 빌드 `2026.11.20-a`)으로 되돌리지 않는다** — 그 마이그레이션(20261120_ticket_hide.sql)과 서버 가드가 라이브라
  웹만 옛 판이 되면 숨긴 회차가 회원 화면에 다시 보이고 구매가 서버에서 거절만 된다(회원 화면·슈퍼어드민 제한 화면 없음).
  출시 전에 main 이 또 움직였으면 그 직전 production 배포 id 로 이 줄을 고친다.
- ⚠ Redeploy 는 Instant Rollback 과 달리 production 도메인 자동 배정을 잠그지 않는다 — **고칠 때까지 main 에 아무것도 푸시하지 않는다**
  (문서 커밋 하나도 출시 후보 웹을 다시 올린다).
- main·Supabase·Codemagic 은 건드리지 않는다. 새 Edge(toss-confirm · toss-order)는 옛 웹과 그대로 맞는다(회원 JWT 경로 — 출시 검토 FW-A).
- 크롬 경로를 끄려면 **toss-return 만** 대시보드에서 지우거나 503 을 주는 판으로 바꾼다.

### 2-2. Edge 를 되돌려야 한다면 — origin/main 판 toss-confirm 을 그대로 다시 올리지 않는다

새 toss-confirm 은 승인 멱등 키가 `taam-confirm-<주문>-<결제키>` 이고(옛 판 `taam-confirm-<주문>`), 결과를 모르는 주문에
`unknown:approving` · `unknown:converting:…` 표시를 남긴다. 옛 판으로 돌린 뒤 그런 주문을 다시 확인하면:

- 옛 판은 다른 멱등 키로 승인 → 토스 `ALREADY_PROCESSED_PAYMENT` → 주문을 `failed` 로 굳힌다 — **카드는 승인 · 티켓 없음 · 자동 취소 없음 · 알림 없음**
  (다시 새 판으로 올려도 `failed` 주문은 `order_not_pending` 으로 안 풀린다).
- 옛 판은 `paid + unknown:converting:…` 을 「이미 처리됨」으로 답한다 — 홀드는 곧 만료, 알림 없음.

꼭 되돌려야 하면:

1. 먼저 toss-return 을 끈다(지우기 · 503 판).
2. 결과를 모르는 주문을 비운다:
   `select order_id, status, fail_reason, payment_key, updated_at from payment_orders where purpose = 'ticket_topup' and fail_reason like 'unknown:%';`
   → 0 줄이 될 때까지 기다리거나, 주문마다 토스 상점관리자에서 결제를 보고 손으로 마무리(완료면 좌석 확정 또는 승인취소 · 예치금 확인).
3. 멱등 키를 새 판과 같게 두고 `paid + unknown:*` 을 「이미」로 답하지 않는 **되돌리기 판**을 만들어 그 함수 이름만 `workflow_dispatch`(functions 칸)로 올린다.
   ⚠ 이 판은 아직 만들어 두지 않았다 — 필요해지면 그때 만든다(아래 「남은 위험」).

### 2-3. main 전체 되돌리기 커밋은 쓰지 않는다

- `supabase_pick.sh` 는 index.ts 가 없는 함수를 건너뛴다 → toss-return 이 라이브에 `verify_jwt=false` 로 남는다.
- send-push · toss-confirm · toss-order 가 옛 판으로 덮인다(위 2-2 의 돈 문제).
- codemagic.yaml · package.json · native/ 가 바뀌어 iOS Codemagic 빌드가 다시 돈다.
- 마이그레이션은 되돌려지지 않는다(`_taam_migrations` 기록이 남는다).

### 2-4. SQL(좌석 홀드 지킴)을 되돌린다

`sql/seat_hold_5min.sql` 의 **`taam_expire_seat_holds()` 부분(26~45줄 함수 + 47줄 grant)만** SQL Editor 로 실행한다
(그 본문 md5 = 라이브였던 `cc348e93…`). 파일 전체를 돌리면 크론을 지웠다 다시 만들고 `taam_release_seat_hold` 를 다시 쓴다(지금 라이브와 같아 무해하지만 불필요).
되돌리면 카드 결제 중 홀드는 다시 5분에 풀리고, 승인 결과 모름 알림(E 판)도 멈춘다. 알림 중복 막기 표 `taam_card_alert_log` 는 남겨 둬도 무해하다(읽는 곳이 없다).

### 2-5. 앱 1.04 를 되돌린다

- Play: 단계적 출시를 멈춘다 · iOS: 제출하지 않는다(또는 다음 판으로). 웹은 1.03(TaamPayNav 없음)과 그대로 맞는다 — 플러그인이 없으면 종전(크롬 마무리 화면) 길.
- `app_version` 을 올렸다면 되돌린다(`min_build` 를 옛 값으로) — 강제 업데이트가 회원을 막지 않게.

---

## 3. 남은 위험 (실기기 · 운영에서 확인)

- **안드로이드 1.04** — 결제 도중 앱이 다시 만들어진 뒤 `restoreState` 로 결제 페이지가 되살아나는지 · 쿠키를 지운 뒤 카카오페이가 이어지는지 ·
  결제 복귀 실패 화면(error.html?pay=1)이 실제 WebView 에서 APK 자산으로 뜨는지 — JVM 에서 실제 Capacitor 8.6.2 소스로는 확인했다.
- **iOS 1.04** — Swift 컴파일은 Codemagic 에서 처음 한다(이 환경엔 Swift 가 없다).
- **토스 주문번호 조회** — 승인 요청 중인 결제를 `GET /v1/payments/orders/{orderId}` 로 물으면 `IN_PROGRESS`(404 가 아님)로 보인다고 가정한다 — 실제 카드로 확인한 적이 없다.
  404 면 「결제 없음」으로 보고 같은 회차 재결제를 허용한다(초대·패키지 결제와 같은 규칙).
- **승인 결과를 모르는 주문(pending + unknown:approving)** — 이제 서버가 12분 뒤 슈퍼어드민에게 한 번 알리고(좌석 정리 크론 · E 판 — 한 번 = 서버 전용 기록 `taam_card_alert_log`, 알림함을 지워도 다시 안 감),
  회원이 같은 회차를 다시 결제하려 하면 토스에 먼저 물어 이어받는다. 회원이 다시 결제하지 않으면 **사람이** 알림을 보고 처리한다(자동 정리 크론은 없다).
  운영자가 알림대로 상점관리자에서 승인취소한 뒤 회원이 「다시 확인」(크롬) · 앱이 다시 요청해도 좌석이 붙지 않는다 — toss-confirm 이 앞선 승인 요청이 있던 주문의 DONE 을
  토스의 지금 상태로 다시 확인하고(취소됐으면 주문을 닫는다 · 예치금 그대로), toss-return 도 토스에서 취소된 결제는 넘기지 않는다(R2-SRV-01).
  ⚠ 「같은 멱등 키의 응답은 취소 뒤에도 저장된 첫 DONE」이라는 토스 동작은 문서·코드 주석 근거 — 실제 카드로 확인한 적이 없다(확인해도 서버는 그 전제 없이 안전하게 돈다).
- **승인 결과를 모르는 결제의 앱 쪽** — 앱이 승인을 직접 요청한 결제(PC · 브라우저 탭 · 앱 안 결제창 · 1.04)는 대기 시트가 같은 결제키로 25초마다 다시 요청하고,
  그 상태를 기기에 기억(`taam_tkt_appr` · localStorage)해 푸시 탭 · 앱 다시 만들기로 페이지가 새로 떠도 좌석을 지킨다(R2-APP-01 · 02 · S2W-APPRLOST-01).
- **Edge 되돌리기 판** — 2-2 의 3 은 만들어 두지 않았다.
