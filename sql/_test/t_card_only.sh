#!/bin/bash
# 선납 카드 결제 티켓 회귀 — 2026-11-29. 먼저: 로컬 pg. 실행: bash sql/_test/t_card_only.sh
#   20261129_ticket_card_only.sql 을 올리고, card_only 회차의 회원 구매 예치금 차감이 막히고
#   일반 회차·초대·패키지·운영 행·환불·우회는 그대로인지 본다.
cd "$(dirname "$0")/../.."
DB=${TAAM_TEST_DB:-t_card_only}; psql -h /tmp -U postgres -d postgres -q -c "drop database if exists $DB" >/dev/null 2>&1; psql -h /tmp -U postgres -d postgres -q -c "create database $DB" >/dev/null
P="psql -h /tmp -U postgres -d $DB -q -At"
U=a1000000-0000-4000-8000-000000000011
$P <<SQL >/dev/null 2>&1
do \$\$ begin if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if; if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if; end \$\$;
create table public.ticket_products(id text primary key, rest_name text);
create table public.tickets(id uuid primary key default gen_random_uuid(), user_id uuid, ticket_product_id text, party_size int, status text, purchase_id text, extra_data jsonb);
create table public.deposit_transactions(id bigserial primary key, user_id uuid, deposit_type text, change_type text, amount bigint, description text, metadata jsonb);
insert into public.ticket_products values ('T1','일반'),('T2','카드전용');
insert into public.tickets(user_id, ticket_product_id, party_size, status, purchase_id, extra_data) values
  ('$U','T2',2,'hold','PAYH-T2_1','{}'), ('$U','T2',2,'hold','PAYH-T2_PKG','{"pkg":"g1"}'), ('$U','T1',2,'hold','PAYH-T1_1','{}');
SQL
$P -f supabase/migrations/20261129_ticket_card_only.sql >/dev/null 2>&1
$P -c "update public.ticket_products set card_only = true where id = 'T2'" >/dev/null

PASS=0; FAIL=0
ok(){ if [ "$2" = "$3" ]; then echo "✅ $1"; PASS=$((PASS+1)); else echo "❌ $1 — 기대 [$3] 실제 [$2]"; FAIL=$((FAIL+1)); fi; }
ins(){ # $1 change_type $2 amount $3 metadata → ok | 오류 코드
  local r; r=$($P -c "insert into public.deposit_transactions(user_id,deposit_type,change_type,amount,metadata) values ('$U','general','$1',$2,'$3'::jsonb)" 2>&1)
  if [ -z "$r" ]; then echo ok; else echo "$r" | grep -o 'CARD_ONLY_TICKET' | head -1; fi; }

ok "일반 회차 예치금 결제 (ticket_id)"             "$(ins ticket_purchase -100 '{"ticket_id":"T1","purchase_id":"PAYH-T1_1"}')" ok
ok "카드 전용 회차 예치금 결제 (ticket_id) 거절"     "$(ins ticket_purchase -100 '{"ticket_id":"T2","purchase_id":"PAYH-T2_1"}')" CARD_ONLY_TICKET
ok "카드 전용 회차 — 구매 id 만으로도 거절"          "$(ins ticket_purchase -100 '{"purchase_id":"PAYH-T2_1"}')" CARD_ONLY_TICKET
ok "카드 전용 회차 — 숫자 ticket_id 도 거절"         "$(ins ticket_purchase -100 '{"ticket_id":"T2"}')" CARD_ONLY_TICKET
ok "초대 결제(invite_id)는 그대로"                  "$(ins ticket_purchase -100 '{"ticket_id":"T2","invite_id":"x","purchase_id":"INV-12345678-1"}')" ok
ok "초대 구매 id(INV-)는 그대로"                    "$(ins ticket_purchase -100 '{"purchase_id":"INV-12345678-1"}')" ok
ok "패키지 결제(package_order)는 그대로"            "$(ins ticket_purchase -100 '{"ticket_id":"T2","purchase_id":"PAYH-T2_PKG","package_order":"g1"}')" ok
ok "패키지 홀드(extra_data.pkg)는 구매 id 만이면 그대로" "$(ins ticket_purchase -100 '{"purchase_id":"PAYH-T2_PKG"}')" ok
ok "카드 전용 회차 환불(양수)은 그대로"              "$(ins ticket_refund 100 '{"ticket_id":"T2","purchase_id":"PAYH-T2_1"}')" ok
ok "인원 줄임(다른 유형)은 그대로"                   "$(ins ticket_pax_change 100 '{"purchase_id":"PAYH-T2_1"}')" ok
ok "관리 차감(admin_deduct)은 그대로"               "$(ins admin_deduct -100 '{"purchase_id":"PAYH-T2_1"}')" ok
ok "metadata 없음은 그대로"                          "$(ins ticket_purchase -100 'null')" ok
r=$($P -c "begin; set local taam.card_only_bypass = '1'; insert into public.deposit_transactions(user_id,deposit_type,change_type,amount,metadata) values ('$U','general','ticket_purchase',-100,'{\"ticket_id\":\"T2\"}'); commit;" 2>&1)
ok "SQL Editor 우회(taam.card_only_bypass)"        "$([ -z "$r" ] && echo ok || echo "$r")" ok
ok "거절된 줄은 남지 않는다"                          "$($P -c "select count(*) from public.deposit_transactions where metadata->>'purchase_id' = 'PAYH-T2_1' and change_type='ticket_purchase'")" 0
$P -c "update public.ticket_products set card_only = false where id = 'T2'" >/dev/null
ok "스위치를 끄면 다시 예치금 결제"                    "$(ins ticket_purchase -100 '{"ticket_id":"T2","purchase_id":"PAYH-T2_1"}')" ok
ok "회원은 가드 함수를 직접 못 부른다"                 "$($P -c "select has_function_privilege('authenticated','public.taam_guard_ledger_card_only()','execute')")" f
X=$($P -f supabase/migrations/20261129_ticket_card_only.sql 2>&1 | grep -c '❌')
ok "다시 RUN 해도 확인 표 ❌ 없음"                    "$X" 0

echo "— 통과 $PASS · 실패 $FAIL"
[ $FAIL -eq 0 ]
