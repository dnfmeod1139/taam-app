#!/bin/bash
# 고정 인원석 1~12인석 회귀 — 2026-11-29. 먼저: 로컬 pg. 실행: bash sql/_test/t_slots12.sh
#   라이브와 md5 가 같은 정원 트리거(20260929_kashikiri_seat_sync3.sql 판) 위에 20261129_ticket_slots_12.sql 을 올리고
#   3·5·12인석 개수 한도 · 없는 인원석 거절(회원 결제 행) · 운영 행 종전 규칙 · 1·2·4 종전 · 판매 수 칸 · 재실행을 본다.
cd "$(dirname "$0")/../.."
DB=${TAAM_TEST_DB:-t_slots12}; psql -h /tmp -U postgres -d postgres -q -c "drop database if exists $DB" >/dev/null 2>&1; psql -h /tmp -U postgres -d postgres -q -c "create database $DB" >/dev/null
P="psql -h /tmp -U postgres -d $DB -q -At"
$P <<'SQL' >/dev/null 2>&1
do $$ begin if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if; if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if; end $$;
create table public.ticket_products(id text primary key, total_pax int, slots jsonb);
create table public.tickets(id bigserial primary key, ticket_product_id text, party_size int, status text, purchase_id text);
create or replace function public.taam_seat_fillable(r int, a int[], s int) returns boolean language sql immutable as $f$ select true $f$;
SQL
S=$(grep -n "create or replace function public.enforce_ticket_capacity" supabase/migrations/20260929_kashikiri_seat_sync3.sql | cut -d: -f1)
sed -n "${S},119p" supabase/migrations/20260929_kashikiri_seat_sync3.sql | $P >/dev/null 2>&1
$P -c "create trigger trg_enforce_ticket_capacity before insert on public.tickets for each row execute function public.enforce_ticket_capacity()" >/dev/null
# 옛 판매 수 함수(라이브 본문)
$P >/dev/null 2>&1 <<'SQL'
create or replace function public.taam_ticket_sold_slots(p_ticket_id text) returns json language sql stable security definer set search_path to 'public' as $function$
  select json_build_object('total', coalesce(sum(party_size), 0)::int, 's1', count(*) filter (where party_size = 1)::int, 's2', count(*) filter (where party_size = 2)::int, 's4', count(*) filter (where party_size = 4)::int)
    from public.tickets where ticket_product_id = p_ticket_id and coalesce(status, '') <> 'cancelled';
$function$;
SQL
PASS=0; FAIL=0
ok(){ if [ "$2" = "$3" ]; then echo "✅ $1"; PASS=$((PASS+1)); else echo "❌ $1 — 기대 [$3] 실제 [$2]"; FAIL=$((FAIL+1)); fi; }
ins(){ local r; r=$($P -c "insert into public.tickets(ticket_product_id,party_size,status,purchase_id) values ('$1',$2,'hold','$3')" 2>&1)
  if [ -z "$r" ]; then echo ok; else echo "$r" | grep -oE 'INVALID_PARTY_SIZE|SLOT_SOLD_OUT|TICKET_SOLD_OUT' | head -1; fi; }

ok "라이브 정원 트리거 md5" "$($P -c "select md5(prosrc) from pg_proc where proname='enforce_ticket_capacity'")" dc48e1872ca0806ddd17bba7f02636e1
$P -c "insert into public.ticket_products values ('T3', 12, '{\"s1\":0,\"s2\":0,\"s4\":0,\"s3\":2}'), ('T2', 8, '{\"s1\":0,\"s2\":3,\"s4\":0}'), ('T12', 12, '{\"s12\":1}'), ('T5', 20, '{\"s5\":2}')" >/dev/null
ok "옛 판: 3인석 회차에 2인 회원 홀드가 지나간다(재현)" "$(ins T3 2 PAYH-a)" ok
ok "옛 판: 2인석만 있는 회차에 3인 회원 홀드가 지나간다(재현)" "$(ins T2 3 PAYH-b)" ok
$P -c "delete from public.tickets" >/dev/null

$P -f supabase/migrations/20261129_ticket_slots_12.sql >/dev/null 2>&1
ok "새 판으로 바뀜" "$($P -c "select (prosrc like '%SLOTS12_20261129%')::text from pg_proc where proname='enforce_ticket_capacity'")" true
ok "3인석 1번째" "$(ins T3 3 PAYH-1)" ok
ok "3인석 2번째" "$(ins T3 3 PAYH-2)" ok
ok "3인석 3번째 → 매진" "$(ins T3 3 PAYH-3)" SLOT_SOLD_OUT
ok "3인석 회차에 2인 회원 홀드 거절" "$(ins T3 2 PAYH-4)" INVALID_PARTY_SIZE
ok "3인석 회차에 1인 카드 폴백(PAYC) 거절" "$(ins T3 1 PAYC-5)" INVALID_PARTY_SIZE
ok "2인석 회차에 3인 회원 홀드 거절(구멍 닫힘)" "$(ins T2 3 PAYH-6)" INVALID_PARTY_SIZE
ok "2인석 회차 2인 회원 홀드는 종전대로" "$(ins T2 2 PAYH-7)" ok
ok "2인석 회차에 1인 초대 홀드는 종전대로 거절" "$(ins T2 1 INVH-8)" INVALID_PARTY_SIZE
ok "2인석 회차에 3인 수동 좌석(MAN)은 종전대로 통과" "$(ins T2 3 MAN-9)" ok
ok "12인석 1개" "$(ins T12 12 PAYH-10)" ok
ok "12인석 두 번째 → 정원 매진" "$(ins T12 12 PAYH-11)" TICKET_SOLD_OUT
ok "5인석 회차 5인" "$(ins T5 5 PAYH-12)" ok
ok "5인석 회차 10인 회원 거절" "$(ins T5 10 PAYH-13)" INVALID_PARTY_SIZE
ok "판매 수 함수에 s3" "$($P -c "select public.taam_ticket_sold_slots('T3')->>'s3'")" 2
ok "판매 수 함수에 s12" "$($P -c "select public.taam_ticket_sold_slots('T12')->>'s12'")" 1
ok "판매 수 함수 total" "$($P -c "select public.taam_ticket_sold_slots('T2')->>'total'")" 5
ok "숫자 아닌 칸은 0" "$($P -c "select public._taam_slot_n('{\"s3\":\"x\"}'::jsonb, 3)")" 0
X=$($P -f supabase/migrations/20261129_ticket_slots_12.sql 2>&1 | grep -c '❌')
ok "다시 RUN 해도 ❌ 없음" "$X" 0
# 모르는 판은 건너뛴다
$P -c "create or replace function public.enforce_ticket_capacity() returns trigger language plpgsql as \$f\$ begin return new; end \$f\$" >/dev/null
X=$($P -f supabase/migrations/20261129_ticket_slots_12.sql 2>&1 | grep -c '❌')
ok "모르는 판이면 ❌ 로 알리고 안 바꾼다" "$([ "$X" -ge 1 ] && echo y)" y
echo "— 통과 $PASS · 실패 $FAIL"
[ $FAIL -eq 0 ]
