#!/bin/bash
# 카드 결제 중 좌석 홀드 지킴 회귀 — 2026-11-16 (supabase/migrations/20261116_card_hold_keep.sql)
#   먼저: 로컬 pg(/tmp:5432). 실행: bash sql/_test/t_card_hold_keep.sh   (DB 이름: TAAM_TEST_DB · 끝나면 지운다)
#   라이브 본문(sql/seat_hold_5min.sql · md5 cc348e93…)을 올린 뒤 마이그레이션을 돌리고, 실제 sync_ticket_soldout v4 · 취소표 전이 트리거 위에서 본다:
#   만료 · 지킴 · 30분 상한(주문 12분) · 다른 용도 · 남의 주문 · 결과 난 주문 · 패키지 홀드 · 처리 중(paid + unknown:*) · card_dep 모양 · 지키는 동안 취소표 없음 · 재실행 · 앞 판(15분 · B 20분) 올림 · 모르는 판.
#   🆕 2026-11-21 (적대 리뷰 3차) C 판 — 표시(unknown:*)는 표시를 단 때(updated_at)부터 12분(S1R3-HK3-02) · 크롬 승인 거절(failed · refused_at)도 12분(S1R3-HK3-01) · 상한 30분
#   🆕 2026-11-21 (출시 검토 S1SRV-R1-02) D 판 — 승인 요청 결과를 모르는 채 12분이 지난 티켓 카드 주문(pending · unknown:approving)을 슈퍼어드민에게 한 번 알린다(14절)
cd "$(dirname "$0")/../.."
DB=${TAAM_TEST_DB:-t_card_hold_keep}
psql -h /tmp -U postgres -d postgres -q -c "drop database if exists $DB" >/dev/null 2>&1; psql -h /tmp -U postgres -d postgres -q -c "create database $DB" >/dev/null
P="psql -h /tmp -U postgres -d $DB -q -At"
M1=c1000000-0000-4000-8000-000000000011; M2=c1000000-0000-4000-8000-000000000012; REST=c2000000-0000-4000-8000-000000000001
SU1=c1000000-0000-4000-8000-0000000000a1; SU2=c1000000-0000-4000-8000-0000000000a2
$P <<SQL >/dev/null 2>&1
create schema auth; create table auth.users(id uuid primary key);
create or replace function auth.uid() returns uuid language sql stable as \$\$ select nullif(current_setting('taam.uid', true),'')::uuid \$\$;
create or replace function public._taam_uid_is_super() returns boolean language sql stable as \$\$ select false \$\$;
create table public.profiles(id uuid primary key, role text, membership_tier text, notif_prefs jsonb not null default '{}'::jsonb, deleted_at timestamptz, display_name text);
create table public.ticket_products(id text primary key, rest_id uuid, rest_name text, date text, time text, total_pax int, slots jsonb, status text default 'active',
  min_tier text default '', sale_state text, sale_open_at text, auto_soldout boolean not null default true);
create table public.tickets(id uuid primary key default gen_random_uuid(), user_id uuid not null, ticket_product_id text, party_size int, status text not null default 'active',
  purchase_id text, extra_data jsonb, created_at timestamptz default now());
create table public.payment_orders(order_id text primary key, user_id uuid, purpose text, amount bigint, currency text, settle_krw bigint, fx_rate numeric, status text,
  payment_key text, method text, receipt_url text, approved_at timestamptz, fail_reason text, metadata jsonb, created_at timestamptz default now(), updated_at timestamptz);
-- 라이브와 같은 updated_at 트리거(trg_touch_payment_orders — 2026-11-21 라이브 확인: new.updated_at := now())
create or replace function public.touch_payment_orders() returns trigger language plpgsql as \$\$ begin new.updated_at := now(); return new; end \$\$;
create trigger trg_touch_payment_orders before update on public.payment_orders for each row execute function public.touch_payment_orders();
create table public.notifications(id uuid primary key default gen_random_uuid(), user_id uuid, type text, title text, body text, url text, payload jsonb, seen boolean default false, created_at timestamptz default now());
create table public.app_config(key text primary key, value jsonb, updated_at timestamptz default now());
create or replace function public.taam_ticket_visible(p text, u uuid) returns boolean language sql stable as \$\$ select true \$\$;
create or replace function public.taam_tier_rank(p text) returns int language sql immutable as \$\$ select case upper(coalesce(p,'')) when 'M' then 3 when 'T' then 2 when 'A' then 1 else 0 end \$\$;
create or replace function public.taam_tier_is_open(p text) returns boolean language sql immutable as \$\$ select upper(coalesce(p,'')) = 'A' \$\$;
create or replace function public.taam_user_tier(p uuid) returns text language sql stable as \$\$ select membership_tier from public.profiles where id = p \$\$;
create schema cron; create table cron.job(jobid int, jobname text, schedule text, command text, active boolean);
insert into cron.job values (3, 'taam_expire_seat_holds', '* * * * *', ' select public.taam_expire_seat_holds(); ', true);
create role anon; create role authenticated;
insert into auth.users values ('$M1'),('$M2');
insert into public.profiles(id, role, membership_tier) values ('$M1','member','M'), ('$M2','member','M'), ('$SU1','superadmin',null), ('$SU2','super_admin',null);
SQL
# 실제 헬퍼: taam_visit_date · taam_seat_fillable · sync_ticket_soldout v4 (t_restock.sh 와 같은 방식)
S0=$(grep -n "create or replace function public.taam_visit_date" sql/visit_reminder.sql | cut -d: -f1); E0=$(grep -n "create or replace function public.taam_visit_reminder_notify" sql/visit_reminder.sql | cut -d: -f1)
sed -n "${S0},$((E0-1))p" sql/visit_reminder.sql | $P >/dev/null 2>&1
S1=$(grep -n "create or replace function public.taam_seat_fillable" sql/ticket_capacity_guard.sql | cut -d: -f1); E1=$(awk -v s=$S1 'NR>s && /^\$\$;/ {print NR; exit}' sql/ticket_capacity_guard.sql)
sed -n "${S1},${E1}p" sql/ticket_capacity_guard.sql | $P >/dev/null 2>&1
S2=$(grep -n "create or replace function public.sync_ticket_soldout" sql/seat_hold_repair.sql | cut -d: -f1); E2=$(grep -n "execute function public.sync_ticket_soldout();" sql/seat_hold_repair.sql | cut -d: -f1)
sed -n "${S2},${E2}p" sql/seat_hold_repair.sql | $P >/dev/null 2>&1
$P -f supabase/migrations/20260929_ticket_restock.sql >/dev/null 2>&1
# 라이브 본문(저장소 판) — 정리 함수 1절 + 권한
S3=$(grep -n "create or replace function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1); E3=$(grep -n "grant execute on function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1)
sed -n "${S3},${E3}p" sql/seat_hold_5min.sql | sed 's/to authenticated;/to authenticated, anon;/' | $P >/dev/null 2>&1

FAIL=0
ok(){ if [ "$2" = "$3" ]; then echo "✅ $1"; else echo "❌ $1  (기대 $2, 실제 $3)"; FAIL=1; fi; }
ok "픽스처: 라이브 본문 md5 cc348e93… · sync v4 · 취소표 트리거" "cc348e93f5ff07e7f97e2e07f8a711d6|1|1" "$($P -c "select md5(prosrc) from pg_proc where proname='taam_expire_seat_holds'")|$($P -c "select count(*) from pg_proc where proname='sync_ticket_soldout'")|$($P -c "select count(*) from pg_trigger where tgname='trg_ticket_restock'")"

FUT=$($P -c "select to_char((now() at time zone 'Asia/Seoul')::date + 30, 'YYYY.MM.DD')")
# ── 시드: 회차 tp1(정원 4 · 매진) · 회차 tp2(정원 8) ──
seed(){
$P <<SQL >/dev/null
delete from public.tickets; delete from public.payment_orders; delete from public.ticket_restock_events; delete from public.ticket_products;
do \$\$ begin if to_regclass('public.taam_card_alert_log') is not null then delete from public.taam_card_alert_log; end if; end \$\$;
insert into public.ticket_products(id,rest_id,rest_name,date,time,total_pax,status) values ('tp1','$REST','미타니','$FUT','19:00',4,'active'), ('tp2','$REST','미타니','$FUT','12:00',8,'active');
-- tp1: 다른 회원 2석 확정 + 카드 결제 중 홀드 2석(6분 전) → 매진
insert into public.tickets(user_id,ticket_product_id,party_size,status,purchase_id,created_at) values ('$M2','tp1',2,'active','PAY-m2', now() - interval '1 hour');
insert into public.tickets(user_id,ticket_product_id,party_size,status,purchase_id,created_at,extra_data) values ('$M1','tp1',2,'hold','PAYH-tp1_A', now() - interval '6 minutes', '{"seatHold":true}');
SQL
}
order_(){  # 주문 하나: id 사용자 홀드 상태 사유 몇분전 [용도]
  local fr="null"; [ -n "$5" ] && fr="'$5'"
  $P -c "insert into public.payment_orders(order_id,user_id,purpose,amount,currency,status,fail_reason,metadata,created_at) values ('$1','$2','${7:-ticket_topup}',400000,'KRW','$4',$fr,jsonb_build_object('hold_purchase_id','$3','total',1000000),now() - interval '$6 minutes')" >/dev/null
}
order_cd(){  # 카드 후속 판(CARD_FAIL_V2) toss-confirm 이 잡을 때 덮은 모양 — metadata = {toss, claim_nonce, card_dep:{hold}} (hold_purchase_id 없음)
  local fr="null"; [ -n "$5" ] && fr="'$5'"
  $P -c "insert into public.payment_orders(order_id,user_id,purpose,amount,currency,status,fail_reason,metadata,created_at) values ('$1','$2','ticket_topup',400000,'KRW','$4',$fr,jsonb_build_object('toss',jsonb_build_object('status','DONE'),'claim_nonce','n1','card_dep',jsonb_build_object('hold','$3','dep',600000)),now() - interval '$6 minutes')" >/dev/null
}
order_up(){  # 🆕 C 판: 주문 하나 + 표시를 단 때(updated_at) — id 사용자 홀드 상태 사유 주문몇분전 표시몇분전 [metadata 덧붙임 json]
  local fr="null"; [ -n "$5" ] && fr="'$5'"
  $P -c "alter table public.payment_orders disable trigger trg_touch_payment_orders; insert into public.payment_orders(order_id,user_id,purpose,amount,currency,status,fail_reason,metadata,created_at,updated_at) values ('$1','$2','ticket_topup',400000,'KRW','$4',$fr,jsonb_build_object('hold_purchase_id','$3','total',1000000) || '${8:-{\}}'::jsonb,now() - interval '$6 minutes', now() - interval '$7 minutes'); alter table public.payment_orders enable trigger trg_touch_payment_orders" >/dev/null
}
sweep(){ $P -c "select (public.taam_expire_seat_holds())->>'released'"; }
hold_st(){ $P -c "select status from public.tickets where purchase_id='${1:-PAYH-tp1_A}'"; }

echo "── 0) 마이그레이션 전(라이브 본문) — 카드 결제 중이어도 5분이면 푼다 · 매진이 풀려 취소표 이벤트"
seed; order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 5
ok "매진 상태로 시작" "soldout" "$($P -c "select status from public.ticket_products where id='tp1'")"
ok "옛 정리: 풀림 1 · 홀드 cancelled · 회차 active · 취소표 이벤트 1" "1|cancelled|active|1" "$(sweep)|$(hold_st)|$($P -c "select status from public.ticket_products where id='tp1'")|$($P -c "select count(*) from public.ticket_restock_events")"

echo "── 마이그레이션"
out=$($P -X -v ON_ERROR_STOP=1 --single-transaction -f supabase/migrations/20261116_card_hold_keep.sql 2>&1)
ok "오류 없음 · ✅ 5 · ❌ 0 · 정보 1" "|5|0|1" "$(echo "$out" | grep -E "^(ERROR|psql:.*ERROR)" | head -1)|$(echo "$out" | grep -c '✅')|$(echo "$out" | grep -c '❌')|$(echo "$out" | grep -c '④ 정보')"
ok "본문 표시 · 권한 그대로(anon·authenticated 실행) · security definer · search_path · 설명" "1|t|t|t|{search_path=public}|1" "$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261127E%'")|$($P -c "select has_function_privilege('anon','public.taam_expire_seat_holds()','execute')")|$($P -c "select has_function_privilege('authenticated','public.taam_expire_seat_holds()','execute')")|$($P -c "select prosecdef from pg_proc where proname='taam_expire_seat_holds'")|$($P -c "select proconfig::text from pg_proc where proname='taam_expire_seat_holds'")|$($P -c "select count(*) from pg_description d join pg_proc p on p.oid=d.objoid where p.proname='taam_expire_seat_holds' and d.description like '%+ 30분%'")"

echo "── 1) 카드 결제 중(pending · 5분 전 주문) · 홀드 6분 → 지킨다 · 매진 그대로 · 취소표 없음"
seed; order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 5
ok "풀림 0 · 홀드 hold · 회차 soldout · 이벤트 0" "0|hold|soldout|0" "$(sweep)|$(hold_st)|$($P -c "select status from public.ticket_products where id='tp1'")|$($P -c "select count(*) from public.ticket_restock_events")"
ok "확인 표 ④(지키는 홀드) = 1" "1" "$($P -c "select count(*) from public.tickets t where t.status='hold' and t.created_at < now() - interval '5 minutes' and exists (select 1 from public.payment_orders o where o.metadata->>'hold_purchase_id' = t.purchase_id and o.user_id = t.user_id and o.status in ('pending','paid'))")"

echo "── 2) 30분 상한(C 판 — 종전 20분) — 홀드 31분 · 주문은 방금(4분 전) → 그래도 푼다"
seed; $P -c "update public.tickets set created_at = now() - interval '31 minutes' where purchase_id='PAYH-tp1_A'" >/dev/null; order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 4
ok "풀림 1 · cancelled · 이벤트 1(종전과 같은 취소표)" "1|cancelled|1" "$(sweep)|$(hold_st)|$($P -c "select count(*) from public.ticket_restock_events")"
echo "── 2b) (S1-SPLIT-05 · HK-03) 결제창을 홀드 5분 뒤에 열었다 — 홀드 16분 · 주문 11분 → 아직 지킨다(앱 대기 시트 12분이 끝나기 전에 서버가 먼저 풀지 않는다)"
seed; $P -c "update public.tickets set created_at = now() - interval '16 minutes' where purchase_id='PAYH-tp1_A'" >/dev/null; order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 11
ok "풀림 0 · hold · soldout · 이벤트 0" "0|hold|soldout|0" "$(sweep)|$(hold_st)|$($P -c "select status from public.ticket_products where id='tp1'")|$($P -c "select count(*) from public.ticket_restock_events")"
echo "── 2c) 같은 홀드로 다시 결제(앞 주문 버림 · 새 주문 3분) — 홀드 13분 → 지킨다 · 홀드 19분이어도 지킨다"
seed; $P -c "update public.tickets set created_at = now() - interval '13 minutes' where purchase_id='PAYH-tp1_A'" >/dev/null; order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 12.5; order_ taamtkt_2 $M1 PAYH-tp1_A pending "" 3
ok "  홀드 13분 → 풀림 0" "0|hold" "$(sweep)|$(hold_st)"
$P -c "update public.tickets set created_at = now() - interval '19 minutes' where purchase_id='PAYH-tp1_A'" >/dev/null
ok "  홀드 19분 → 풀림 0" "0|hold" "$(sweep)|$(hold_st)"

echo "── 2d) (S1R3-HK3-02) 홀드 21분(B 판 상한을 넘음)인데 결제키를 받은 주문의 승인 확인 중(표시 2분 전) → 지킨다"
seed; $P -c "update public.tickets set created_at = now() - interval '21 minutes' where purchase_id='PAYH-tp1_A'" >/dev/null; order_up taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 15 2
ok "  풀림 0 · hold" "0|hold" "$(sweep)|$(hold_st)"

echo "── 3) 주문이 12분 넘음(13분 전) → 지키지 않는다"
seed; $P -c "update public.tickets set created_at = now() - interval '14 minutes' where purchase_id='PAYH-tp1_A'" >/dev/null; order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 13
ok "풀림 1" "1|cancelled" "$(sweep)|$(hold_st)"

echo "── 4) 결과가 난 주문 — failed · canceled · paid(표시 없음) · pending + 다른 사유 → 지키지 않는다"
for c in "failed|hold_gone_before_payment" "canceled|seat_lost_refunded" "paid|" "pending|amount_mismatch_client" "failed|unknown:approving"; do
  st=${c%%|*}; fr=${c#*|}
  seed; order_ taamtkt_1 $M1 PAYH-tp1_A "$st" "$fr" 5
  ok "  $st · '${fr}' → 풀림" "1|cancelled" "$(sweep)|$(hold_st)"
done

echo "── 4b) (S1R3-HK3-01) 크롬에서 토스가 승인을 거절(failed · metadata.refused_at — toss-confirm) → 거절 뒤 12분 지킨다 · 13분 지나면 푼다 · 거절 표시 없는 failed 는 종전대로 푼다"
seed; order_up taamtkt_1 $M1 PAYH-tp1_A failed "한도초과" 8 1 '{"refused_at":"2026-11-21T00:00:00Z"}'
ok "  거절 1분 뒤 · 홀드 6분 → 풀림 0 · hold · soldout · 이벤트 0" "0|hold|soldout|0" "$(sweep)|$(hold_st)|$($P -c "select status from public.ticket_products where id='tp1'")|$($P -c "select count(*) from public.ticket_restock_events")"
seed; order_up taamtkt_1 $M1 PAYH-tp1_A failed "한도초과" 20 13 '{"refused_at":"2026-11-21T00:00:00Z"}'
ok "  거절 13분 뒤 → 풀림 1" "1|cancelled" "$(sweep)|$(hold_st)"
seed; order_up taamtkt_1 $M1 PAYH-tp1_A failed "amount_mismatch_client" 5 1
ok "  거절 표시 없는 failed(금액 불일치) → 풀림 1" "1|cancelled" "$(sweep)|$(hold_st)"
seed; order_up taamtkt_x $M2 PAYH-tp1_A failed "한도초과" 5 1 '{"refused_at":"2026-11-21T00:00:00Z"}'
ok "  남의 주문의 거절 → 풀림 1" "1|cancelled" "$(sweep)|$(hold_st)"
echo "── 4c) (S1R3-HK3-02) 표시(unknown:*)는 표시를 단 때부터 12분 — 주문 15분 전 · 표시 2분 전 → 지킨다 · 표시 13분 전 → 푼다 · 표시 없는 미결제는 주문 시각"
for c in "pending|unknown:approving|15|2|0|hold" "paid|unknown:converting:n9|15|2|0|hold" "paid|unknown:converting:n9:alerted|25|3|0|hold" "pending|unknown:approving|20|13|1|cancelled" "paid|unknown:converting:n9|20|13|1|cancelled" "pending||13|1|1|cancelled"; do
  IFS='|' read -r st fr oc uc er eh <<< "$c"
  seed; $P -c "update public.tickets set created_at = now() - interval '$((oc + 1)) minutes' where purchase_id='PAYH-tp1_A'" >/dev/null
  order_up taamtkt_1 $M1 PAYH-tp1_A "$st" "$fr" "$oc" "$uc"
  ok "  $st · '${fr}' · 주문 ${oc}분 · 표시 ${uc}분 → $eh" "$er|$eh" "$(sweep)|$(hold_st)"
done

echo "── 5) 결과 전 표시 — pending + unknown:approving(카드 후속 판) · paid + unknown:converting(처리 중) · :alerted → 지킨다"
for c in "pending|unknown:approving" "paid|unknown:converting:abc123def456" "paid|unknown:converting:abc123def456:alerted" "pending|"; do
  st=${c%%|*}; fr=${c#*|}
  seed; order_ taamtkt_1 $M1 PAYH-tp1_A "$st" "$fr" 5
  ok "  $st · '${fr}' → 지킴" "0|hold" "$(sweep)|$(hold_st)"
done

echo "── 5b) (S1-HK-01) 카드 후속 판 toss-confirm 이 잡을 때 metadata 를 {toss, claim_nonce, card_dep} 로 덮었다 — card_dep.hold 로도 찾는다"
seed; order_cd taamtkt_1 $M1 PAYH-tp1_A paid "unknown:converting:n1" 5
ok "  paid + unknown:converting · card_dep.hold → 지킴 · soldout · 이벤트 0" "0|hold|soldout|0" "$(sweep)|$(hold_st)|$($P -c "select status from public.ticket_products where id='tp1'")|$($P -c "select count(*) from public.ticket_restock_events")"
seed; order_cd taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 5
ok "  pending + unknown:approving · card_dep.hold → 지킴" "0|hold" "$(sweep)|$(hold_st)"
seed; order_cd taamtkt_x $M2 PAYH-tp1_A paid "unknown:converting:n1" 5
ok "  남의 주문의 card_dep.hold → 풀림" "1|cancelled" "$(sweep)|$(hold_st)"
seed; order_cd taamtkt_1 $M1 PAYH-tp1_A paid "" 5
ok "  card_dep.hold 인데 결과가 났다(paid · 표시 없음) → 풀림" "1|cancelled" "$(sweep)|$(hold_st)"
ok "  확인 표 ④ 도 card_dep 를 센다" "1" "$(seed; order_cd taamtkt_1 $M1 PAYH-tp1_A paid "unknown:converting:n1" 5; $P -X -f supabase/migrations/20261116_card_hold_keep.sql 2>/dev/null | grep '④ 정보' | sed 's/.*|//' | tr -d ' ')"

echo "── 6) 남의 주문(다른 회원이 이 홀드 id 를 적음) → 지키지 않는다"
seed; order_ taamtkt_x $M2 PAYH-tp1_A pending "" 5
ok "풀림 1" "1|cancelled" "$(sweep)|$(hold_st)"

echo "── 7) 다른 용도(invite_topup · package_topup)의 주문 → 지키지 않는다"
seed; order_ taaminv_1 $M1 PAYH-tp1_A pending "" 5 invite_topup
ok "invite_topup → 풀림" "1|cancelled" "$(sweep)|$(hold_st)"
seed; order_ taampkg_1 $M1 PAYH-tp1_A pending "" 5 package_topup
ok "package_topup → 풀림" "1|cancelled" "$(sweep)|$(hold_st)"

echo "── 8) 패키지 홀드(extra_data.pkg) — 티켓 주문이 그 id 를 적었어도 종전대로 푼다"
seed; $P -c "update public.tickets set extra_data = '{\"pkg\":\"pk1\",\"seatHold\":true}' where purchase_id='PAYH-tp1_A'" >/dev/null; order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 5
ok "풀림 1" "1|cancelled" "$(sweep)|$(hold_st)"

echo "── 9) 여러 홀드 — 결제 중인 것만 지키고 나머지는 푼다 · 5분 안 홀드는 원래 안 푼다 · PAYH 아닌 홀드(INVH)는 손대지 않는다"
seed
$P <<SQL >/dev/null
insert into public.tickets(user_id,ticket_product_id,party_size,status,purchase_id,created_at) values
  ('$M2','tp2',2,'hold','PAYH-tp2_B', now() - interval '7 minutes'),
  ('$M2','tp2',2,'hold','PAYH-tp2_C', now() - interval '2 minutes'),
  ('$M2','tp2',2,'hold','INVH-tp2_D', now() - interval '9 minutes');
SQL
order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 6
ok "풀림 1(B) · A hold · B cancelled · C hold · INVH hold" "1|hold|cancelled|hold|hold" "$(sweep)|$(hold_st)|$(hold_st PAYH-tp2_B)|$(hold_st PAYH-tp2_C)|$(hold_st INVH-tp2_D)"

echo "── 10) 지키는 동안 승인 → 홀드가 그대로 active 로 바뀐다(좌석 새로 잡기 · 취소표 없음) · 결과가 나면 다음 정리는 손대지 않는다"
seed; order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 9
sweep >/dev/null
$P -c "update public.payment_orders set status='paid', fail_reason='unknown:converting:n1' where order_id='taamtkt_1'; update public.tickets set status='active', extra_data='{\"order_id\":\"taamtkt_1\"}' where purchase_id='PAYH-tp1_A' and status='hold'; update public.payment_orders set fail_reason=null where order_id='taamtkt_1'" >/dev/null
ok "홀드 → active · 회차 soldout · 이벤트 0 · 다음 정리 0" "active|soldout|0|0" "$(hold_st)|$($P -c "select status from public.ticket_products where id='tp1'")|$($P -c "select count(*) from public.ticket_restock_events")|$(sweep)"

echo "── 11) 결제를 그만둔 회원 — 앱이 「결제 취소하고 좌석 반납」(taam_release_seat_hold 와 같은 UPDATE) → 지킴과 무관하게 바로 풀린다"
seed; order_ taamtkt_1 $M1 PAYH-tp1_A pending "" 5
$P -c "update public.tickets set status='cancelled' where purchase_id='PAYH-tp1_A' and status='hold' and user_id='$M1'" >/dev/null
ok "cancelled · 이벤트 1(그때 취소표)" "cancelled|1" "$(hold_st)|$($P -c "select count(*) from public.ticket_restock_events")"

echo "── 12) 재실행 — 이미 지킴 판이면 그대로 ✅"
out2=$($P -X -v ON_ERROR_STOP=1 --single-transaction -f supabase/migrations/20261116_card_hold_keep.sql 2>&1)
ok "재실행: ✅ 5 · ❌ 0 · 「이미 지킴 판」" "5|0|1" "$(echo "$out2" | grep -c '✅')|$(echo "$out2" | grep -c '❌')|$(echo "$out2" | grep -c '이미 지킴 판')"

echo "── 12b) 이 파일의 앞 판(15분 · HOLD_KEEP_20261116 · hold_purchase_id 만)이 깔린 DB → 이 판으로 올린다"
OLDF=$(mktemp); git show 7b4e212:supabase/migrations/20261116_card_hold_keep.sql > "$OLDF" 2>/dev/null
if [ -s "$OLDF" ]; then
  S4=$(grep -n "create or replace function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1); E4=$(grep -n "grant execute on function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1)
  sed -n "${S4},${E4}p" sql/seat_hold_5min.sql | sed 's/to authenticated;/to authenticated, anon;/' | $P >/dev/null 2>&1
  $P -X -f "$OLDF" >/dev/null 2>&1
  ok "  앞 판이 깔렸다(15분 표시)" "1|0" "$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261116 %'")|$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261116B%'")"
  out4=$($P -X -v ON_ERROR_STOP=1 --single-transaction -f supabase/migrations/20261116_card_hold_keep.sql 2>&1)
  ok "  올림: ✅ 5 · ❌ 0 · 표시 E · 30분" "5|0|1|1" "$(echo "$out4" | grep -c '✅')|$(echo "$out4" | grep -c '❌')|$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261127E%'")|$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%30 minutes%'")"
else echo "  (git 기록 없음 — 건너뜀)"; fi
rm -f "$OLDF"

echo "── 12c) B 판(20분 · HOLD_KEEP_20261116B — e887c46)이 깔린 DB → D 판으로 올린다"
OLDB=$(mktemp); git show e887c46:supabase/migrations/20261116_card_hold_keep.sql > "$OLDB" 2>/dev/null
if [ -s "$OLDB" ]; then
  S5=$(grep -n "create or replace function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1); E5=$(grep -n "grant execute on function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1)
  sed -n "${S5},${E5}p" sql/seat_hold_5min.sql | sed 's/to authenticated;/to authenticated, anon;/' | $P >/dev/null 2>&1
  $P -X -f "$OLDB" >/dev/null 2>&1
  ok "  B 판이 깔렸다" "1" "$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261116B%'")"
  out5=$($P -X -v ON_ERROR_STOP=1 --single-transaction -f supabase/migrations/20261116_card_hold_keep.sql 2>&1)
  ok "  올림: ✅ 5 · ❌ 0 · 표시 E" "5|0|1" "$(echo "$out5" | grep -c '✅')|$(echo "$out5" | grep -c '❌')|$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261127E%'")"
else echo "  (git 기록 없음 — 건너뜀)"; fi
rm -f "$OLDB"

echo "── 12d) C 판(30분 · HOLD_KEEP_20261121C — edd9183 · 라이브에 올라간 적 없음)이 깔린 DB → D 판으로 올린다"
OLDC=$(mktemp); git show edd9183:supabase/migrations/20261116_card_hold_keep.sql > "$OLDC" 2>/dev/null
if [ -s "$OLDC" ]; then
  S6=$(grep -n "create or replace function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1); E6=$(grep -n "grant execute on function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1)
  sed -n "${S6},${E6}p" sql/seat_hold_5min.sql | sed 's/to authenticated;/to authenticated, anon;/' | $P >/dev/null 2>&1
  $P -X -f "$OLDC" >/dev/null 2>&1
  ok "  C 판이 깔렸다" "1" "$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261121C%'")"
  out6=$($P -X -v ON_ERROR_STOP=1 --single-transaction -f supabase/migrations/20261116_card_hold_keep.sql 2>&1)
  ok "  올림: ✅ 5 · ❌ 0 · 표시 E · 권한 그대로" "5|0|1|t" "$(echo "$out6" | grep -c '✅')|$(echo "$out6" | grep -c '❌')|$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261127E%'")|$($P -c "select has_function_privilege('anon','public.taam_expire_seat_holds()','execute')")"
else echo "  (git 기록 없음 — 건너뜀)"; fi
rm -f "$OLDC"

echo "── 12e) D 판(HOLD_KEEP_20261121D — 148fd45 · 라이브에 올라간 적 없음)이 깔린 DB → E 판으로 올린다"
OLDD=$(mktemp); git show 148fd45:supabase/migrations/20261116_card_hold_keep.sql > "$OLDD" 2>/dev/null
if [ -s "$OLDD" ]; then
  S7=$(grep -n "create or replace function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1); E7=$(grep -n "grant execute on function public.taam_expire_seat_holds" sql/seat_hold_5min.sql | cut -d: -f1)
  sed -n "${S7},${E7}p" sql/seat_hold_5min.sql | sed 's/to authenticated;/to authenticated, anon;/' | $P >/dev/null 2>&1
  $P -X -f "$OLDD" >/dev/null 2>&1
  ok "  D 판이 깔렸다" "1" "$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261121D%'")"
  out7=$($P -X -v ON_ERROR_STOP=1 --single-transaction -f supabase/migrations/20261116_card_hold_keep.sql 2>&1)
  ok "  올림: ✅ 5 · ❌ 0 · 표시 E · 알림 기록 표 사용" "5|0|1|1" "$(echo "$out7" | grep -c '✅')|$(echo "$out7" | grep -c '❌')|$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%HOLD_KEEP_20261127E%'")|$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%taam_card_alert_log%'")"
else echo "  (git 기록 없음 — 건너뜀)"; fi
rm -f "$OLDD"

echo "── 14) (출시 검토 S1SRV-R1-02 · D 판) 승인 요청 결과를 모르는 채 12분이 지난 주문(pending · unknown:approving) → 슈퍼어드민에게 한 번"
nalert(){ $P -c "select count(*) from public.notifications where type='seat_hold_convert_failed' and payload->>'kind'='approving_unknown' and payload->>'order_id'='${1:-taamtkt_1}'"; }
$P -c "delete from public.notifications" >/dev/null
seed; order_up taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 20 13
J14=$($P -c "select public.taam_expire_seat_holds()::text")
ok "  첫 정리: 알림 2(슈퍼어드민 둘) · 결과 alerted 1 · 홀드는 종전대로 풀림 · 주문 줄 그대로(updated_at 안 바뀜)" "2|1|cancelled|pending|unknown:approving|t" "$(nalert)|$(echo "$J14" | sed -n 's/.*"alerted" *: *\([0-9]*\).*/\1/p')|$(hold_st)|$($P -c "select status from public.payment_orders where order_id='taamtkt_1'")|$($P -c "select fail_reason from public.payment_orders where order_id='taamtkt_1'")|$($P -c "select updated_at < now() - interval '12 minutes' from public.payment_orders where order_id='taamtkt_1'")"
ok "  알림 본문 · 주문번호 · 원장 열기(actor_id) · 슈퍼어드민에게만" "1|1|2" "$($P -c "select count(distinct body) from public.notifications where payload->>'kind'='approving_unknown' and body like '%taamtkt_1%' and body like '%₩400,000%' and body like '%토스 상점관리자%'")|$($P -c "select count(distinct payload->>'actor_id') from public.notifications where payload->>'kind'='approving_unknown' and payload->>'actor_id'='$M1'")|$($P -c "select count(*) from public.notifications n join public.profiles p on p.id=n.user_id where payload->>'kind'='approving_unknown' and p.role in ('superadmin','super_admin')")"
ok "  다음 정리들: 그대로 2(한 번만) · 결과 alerted 0" "2|0" "$(sweep >/dev/null; sweep >/dev/null; nalert)|$($P -c "select (public.taam_expire_seat_holds())->>'alerted'")"
$P -c "delete from public.notifications" >/dev/null
for c in "pending|unknown:approving|20|5|0" "paid|unknown:converting:n9|20|13|0" "pending||20|20|0" "failed|한도초과|20|13|0" "pending|unknown:approving|4000|13|0"; do
  IFS='|' read -r st fr oc uc ea <<< "$c"
  seed; order_up taamtkt_1 $M1 PAYH-tp1_A "$st" "$fr" "$oc" "$uc"
  ok "  $st · '${fr}' · 주문 ${oc}분 · 표시 ${uc}분 → 알림 $ea" "$ea" "$(sweep >/dev/null; nalert)"
done
seed; $P -c "insert into public.payment_orders(order_id,user_id,purpose,amount,currency,status,fail_reason,metadata,created_at) values ('taaminv_1','$M1','invite_topup',400000,'KRW','pending','unknown:approving','{}'::jsonb, now() - interval '20 minutes')" >/dev/null
$P -c "alter table public.payment_orders disable trigger trg_touch_payment_orders; update public.payment_orders set updated_at = now() - interval '13 minutes' where order_id='taaminv_1'; alter table public.payment_orders enable trigger trg_touch_payment_orders" >/dev/null
ok "  다른 용도(invite_topup) → 알림 0" "0" "$(sweep >/dev/null; nalert taaminv_1)"
echo "── 14b) 회원이 자기 알림함에 같은 모양의 줄을 넣어도(notif_insert) 슈퍼어드민 알림은 간다 · 슈퍼어드민이 없으면 조용히 0"
$P -c "delete from public.notifications" >/dev/null
seed; order_up taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 20 13
$P -c "insert into public.notifications(user_id,type,title,body,url,payload) values ('$M1','seat_hold_convert_failed','x','x','/',jsonb_build_object('kind','approving_unknown','order_id','taamtkt_1','via','hold_keep_cron'))" >/dev/null
ok "  회원 줄 1 + 슈퍼어드민 2" "3" "$(sweep >/dev/null; nalert)"
$P -c "delete from public.notifications; update public.profiles set role='member' where id in ('$SU1','$SU2')" >/dev/null
ok "  슈퍼어드민 없음 → 오류 없이 released 결과 · 알림 0" "t|0" "$($P -c "select (public.taam_expire_seat_holds())->>'released' is not null")|$(nalert)"
$P -c "update public.profiles set role='superadmin' where id='$SU1'; update public.profiles set role='super_admin' where id='$SU2'" >/dev/null
echo "── 14c) 알림이 실패해도(notifications 표 잠깐 없음) 좌석 정리는 그대로"
seed; order_up taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 20 13
$P -c "alter table public.notifications rename to notifications_x" >/dev/null
ok "  홀드 풀림 1 · 오류 없음" "1|cancelled" "$(sweep 2>/dev/null)|$(hold_st)"
$P -c "alter table public.notifications_x rename to notifications" >/dev/null
echo "── 14d) taam_admin_push 가 있으면 푸시도 한 번 · 푸시가 오류여도 벨은 남는다"
$P -c "create table public._push_log(t text, b text, tag text); create or replace function public.taam_admin_push(p_title text, p_body text, p_url text default '/', p_tag text default null, p_category text default 'admin') returns jsonb language plpgsql as \$\$ begin insert into public._push_log values (p_title, p_body, p_tag); return '{}'::jsonb; end \$\$" >/dev/null
$P -c "delete from public.notifications" >/dev/null
seed; order_up taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 20 13
ok "  푸시 1(태그 taam-capprv-주문) · 벨 2 · 다음 정리에 또 안 감" "1|taam-capprv-taamtkt_1|2|1" "$(sweep >/dev/null; $P -c "select count(*) from public._push_log")|$($P -c "select tag from public._push_log limit 1")|$(nalert)|$(sweep >/dev/null; $P -c "select count(*) from public._push_log")"
$P -c "create or replace function public.taam_admin_push(p_title text, p_body text, p_url text default '/', p_tag text default null, p_category text default 'admin') returns jsonb language plpgsql as \$\$ begin raise exception 'push down'; end \$\$; delete from public.notifications" >/dev/null
seed; order_up taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 20 13
ok "  푸시 오류 → 벨 2 · 홀드 풀림" "2|cancelled" "$(sweep >/dev/null; nalert)|$(hold_st)"
$P -c "drop function public.taam_admin_push(text,text,text,text,text); drop table public._push_log" >/dev/null
echo "── 14e) (출시 검토 2차 R2-SRV-02) 슈퍼어드민이 알림함을 「모두 지우기」해도 같은 주문을 다시 알리지 않는다 · 꽂은 줄이 알림을 막지 못한다"
$P -c "create table public._push_log(t text, b text, tag text); create or replace function public.taam_admin_push(p_title text, p_body text, p_url text default '/', p_tag text default null, p_category text default 'admin') returns jsonb language plpgsql as \$\$ begin insert into public._push_log values (p_title, p_body, p_tag); return '{}'::jsonb; end \$\$" >/dev/null
$P -c "delete from public.notifications" >/dev/null
seed; order_up taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 20 13
sweep >/dev/null; sweep >/dev/null
for i in 1 2 3; do $P -c "delete from public.notifications where user_id in ('$SU1','$SU2')" >/dev/null; sweep >/dev/null; done
ok "  지우기 3번 뒤: 푸시 1 · 벨 0(지운 채) · 기록 1" "1|0|1" "$($P -c "select count(*) from public._push_log")|$(nalert)|$($P -c "select count(*) from public.taam_card_alert_log where order_id='taamtkt_1' and kind='approving_unknown'")"
$P -c "delete from public.notifications; delete from public._push_log" >/dev/null
seed; order_up taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 20 13
$P -c "insert into public.notifications(user_id,type,title,body,url,payload) select id,'seat_hold_convert_failed','x','x','/',jsonb_build_object('kind','approving_unknown','order_id','taamtkt_1','via','taam_notify_admins') from public.profiles where role in ('superadmin','super_admin')" >/dev/null
ok "  회원이 taam_notify_admins 로 꽂은 줄 2 + 진짜 알림 2 · 푸시 1" "4|1" "$(sweep >/dev/null; nalert)|$($P -c "select count(*) from public._push_log")"
ok "  기록 표: RLS 켬 · authenticated/anon 읽기 불가" "t|f|f" "$($P -c "select relrowsecurity from pg_class where oid='public.taam_card_alert_log'::regclass")|$($P -c "select has_table_privilege('authenticated','public.taam_card_alert_log','select')")|$($P -c "select has_table_privilege('anon','public.taam_card_alert_log','select')")"
$P -c "drop function public.taam_admin_push(text,text,text,text,text); drop table public._push_log; delete from public.notifications" >/dev/null
seed; order_up taamtkt_1 $M1 PAYH-tp1_A pending "unknown:approving" 20 13
ok "  확인 표 ⑤ 정보(알림 대상 주문 수) = 1" "1" "$($P -X -f supabase/migrations/20261116_card_hold_keep.sql 2>/dev/null | grep '⑤ 정보' | sed 's/.*|//' | tr -d ' ')"

echo "── 13) 모르는 판 — 라이브 본문이 다르면 건드리지 않고 ❌"
$P -c "create or replace function public.taam_expire_seat_holds() returns json language plpgsql security definer set search_path = public as \$\$ begin return json_build_object('released', 0, 'odd', true); end; \$\$" >/dev/null
out3=$($P -X -v ON_ERROR_STOP=1 --single-transaction -f supabase/migrations/20261116_card_hold_keep.sql 2>&1)
ok "모르는 판 → ❌ 1 · 본문 그대로(odd)" "1|1" "$(echo "$out3" | grep -c '❌ 바뀌지 않음')|$($P -c "select count(*) from pg_proc where proname='taam_expire_seat_holds' and prosrc like '%odd%'")"

psql -h /tmp -U postgres -d postgres -q -c "drop database if exists $DB" >/dev/null 2>&1
echo; [ $FAIL = 0 ] && echo "=== 전부 통과 ===" || { echo "=== 실패 있음 ==="; exit 1; }
