#!/bin/bash
# 특정 회원에게 티켓 숨기기 회귀 — 2026-11-20 (supabase/migrations/20261120_ticket_hide.sql)
#   먼저: 로컬 pg(/tmp 소켓). 실행: bash sql/_test/t_ticket_hide.sh   (DB 이름: TH_DB=… 로 바꿀 수 있다 · 기본 t_ticket_hide · _unk · _brk 도 만든다)
#   픽스처: fx_ticket_hide_schema.sql(라이브 모양 표 · Supabase 기본 권한) → fx_ticket_hide_live_2026-11-20/*.sql(라이브 pg_get_functiondef 원문 46개 · 2026-11-20 · 파트너 조회 10개는 2026-11-21 읽기 전용으로 받음)
#   [수정1 …] 표시 검사 = 2026-11-21 수정 1차(카드 폴백 order_id · 홀드 확정 · 비로그인 방문 횟수·전용 명단 탐색 · 승인 대기 id · 파트너 방문 수) — 고치기 전 판(TH_MIG=그 파일)에서 ❌
#   [수정2 …] 표시 검사 = 2026-11-21 수정 2차(패키지 묶음 등록·카드 주문 입구 가드 · 대관 게스트 시트 방문 횟수) — 수정 1차 판(874b6ee)에서 ❌
#   [수정3 …] 표시 검사 = 2026-11-21 수정 3차(승인 대기 회차 명단 금지 · 통계 managers · 한 건 확인 manager · 확인 표 ⑲) — 수정 2차 판(9815901)에서 ❌
#   [수정5 …] 표시 검사 = 2026-11-21 수정 5차(패키지 카드 확정도 가드 · 승인 대기 회차의 대기 명단 → 승인 때 적용 · 노쇼+반환은 방문 아님) — 수정 4차 판(891dd81)에서 ❌
#           D-5 는 따로 만든 DB(${DB}_pkg)에 fx_ticket_hide_live_2026-11-20/pkg/(라이브 원문 — 패키지 함수 8개 · tickets 가드 · 연결)를 더 올린다
#           → fx_ticket_hide_wiring.sql(라이브 정책·함수 권한·tickets 트리거). 함수 원문이 라이브 md5 와 같은지부터 본다.
#   세션: 서버 = psql -U postgres(SQL Editor·마이그레이션) · 앱 = psql -U taam_t_authn 뒤 set role(PostgREST 처럼 session_user 가 postgres 가 아니다).
cd "$(dirname "$0")/../.."
FX=sql/_test/fx_ticket_hide_live_2026-11-20; MIG=${TH_MIG:-supabase/migrations/20261120_ticket_hide.sql}
DB=${TH_DB:-t_ticket_hide}; DBU=${DB}_unk; DBB=${DB}_brk
H="-h /tmp -X -q"
FAIL=0; N=0
ok(){ N=$((N+1)); if [ "$2" = "$3" ]; then echo "✅ $1"; else echo "❌ $1  (기대 [$2] · 실제 [$3])"; FAIL=$((FAIL+1)); fi; }

SU=a0000000-0000-4000-8000-0000000000ff; M=a0000000-0000-4000-8000-000000000001; MX=a0000000-0000-4000-8000-000000000002
T=a0000000-0000-4000-8000-000000000003;  A=a0000000-0000-4000-8000-000000000004;  N_=a0000000-0000-4000-8000-000000000005
PT=a0000000-0000-4000-8000-000000000007; BAN=a0000000-0000-4000-8000-000000000008; BEX=a0000000-0000-4000-8000-000000000009
REG=a0000000-0000-4000-8000-00000000000a; PB=a0000000-0000-4000-8000-00000000000b; BT=a0000000-0000-4000-8000-00000000000c
PP=a0000000-0000-4000-8000-00000000000d; PS=a0000000-0000-4000-8000-00000000000e; REP=a0000000-0000-4000-8000-00000000000f
DEL=a0000000-0000-4000-8000-000000000010; TST=a0000000-0000-4000-8000-000000000011; NP=a0000000-0000-4000-8000-000000000012
GH=a0000000-0000-4000-8000-000000000013
G1=a0000000-0000-4000-8000-000000000021; G2=a0000000-0000-4000-8000-000000000022; G3=a0000000-0000-4000-8000-000000000023; GX=a0000000-0000-4000-8000-000000000024
G4=a0000000-0000-4000-8000-000000000025
RA=b0000000-0000-4000-8000-00000000000a; RB=b0000000-0000-4000-8000-00000000000b; RC=b0000000-0000-4000-8000-00000000000c
ALLU="$SU $M $MX $T $A $N_ $PT $BAN $BEX $REG $PB $BT $PP $PS $REP $DEL $TST"

build(){ # build <db> — 표 → 라이브 함수 원문 → 정책·권한·트리거 → 씨앗
  local d=$1 P
  psql $H -U postgres -d postgres -c "drop database if exists $d" >/dev/null 2>&1
  psql $H -U postgres -d postgres -c "create database $d" >/dev/null || { echo "DB 생성 실패 $d"; exit 1; }
  P="psql $H -U postgres -d $d -At -v ON_ERROR_STOP=1"
  $P -f sql/_test/fx_ticket_hide_schema.sql >/dev/null 2>&1 || { echo "FIXTURE(schema) FAIL"; exit 1; }
  for f in $FX/*.sql; do
    { echo "set check_function_bodies = off;"; cat "$f"; } | $P >/dev/null || { echo "LOAD FAIL $f"; exit 1; }
  done
  $P -f sql/_test/fx_ticket_hide_wiring.sql >/dev/null || { echo "FIXTURE(wiring) FAIL"; exit 1; }
  $P >/dev/null <<SQL || { echo "SEED FAIL"; exit 1; }
insert into auth.users select unnest(array['$SU','$M','$MX','$T','$A','$N_','$PT','$BAN','$BEX','$REG','$PB','$BT','$PP','$PS','$REP','$DEL','$TST','$NP','$G1','$G2','$G3','$GX','$G4']::uuid[]);
insert into public.profiles(id, display_name, phone, email, role, membership_tier, membership_expires_at, deleted_at, is_test) values
 ('$SU', '이름-SU',  '010-9000-00ff', 'su@th.example',  'super_admin', 'M', now() + interval '300 days', null, false),
 ('$M',  '이름-M',   '010-9000-0001', 'm@th.example',   'member', 'M', now() + interval '300 days', null, false),
 ('$MX', '이름-MX',  '010-9000-0002', 'mx@th.example',  'member', 'M', now() - interval '3 days',   null, false),
 ('$T',  '이름-T',   '010-9000-0003', 't@th.example',   'member', 'T', null, null, false),
 ('$A',  '이름-A',   '010-9000-0004', 'a@th.example',   'member', 'A', null, null, false),
 ('$N_', '이름-N',   '010-9000-0005', 'n@th.example',   'member', null, null, null, false),
 ('$PT', '이름-PT',  '010-9000-0007', 'pt@th.example',  'member', 'T', null, null, false),
 ('$BAN','이름-BAN', '010-9000-0008', 'ban@th.example', 'member', 'T', null, null, false),
 ('$BEX','이름-BEX', '010-9000-0009', 'bex@th.example', 'member', 'T', null, null, false),
 ('$REG','이름-REG', '010-9000-000a', 'reg@th.example', 'member', 'T', null, null, false),
 ('$PB', '이름-PB',  '010-9000-000b', 'pb@th.example',  'member', 'T', null, null, false),
 ('$BT', '이름-BT',  '010-9000-000c', 'bt@th.example',  'member', 'T', null, null, false),
 ('$PP', '이름-PP',  '010-9000-000d', 'pp@th.example',  'member', 'T', null, null, false),
 ('$PS', '이름-PS',  '010-9000-000e', 'ps@th.example',  'member', 'T', null, null, false),
 ('$REP','이름-REP', '010-9000-000f', 'rep@th.example', 'member', 'M', now() + interval '300 days', null, false),
 ('$DEL','이름-DEL', '010-9000-0010', 'del@th.example', 'member', 'T', null, now(), false),
 ('$TST','이름-TST', '010-9000-0011', 'tst@th.example', 'member', 'T', null, null, true),
 ('$G1', '이름-G1',  '010-9000-0021', 'g1@th.example',  'member', 'T', null, null, false),
 ('$G2', '이름-G2',  '010-9000-0022', 'g2@th.example',  'member', 'T', null, null, false),
 ('$G3', '이름-G3',  '010-9000-0023', 'g3@th.example',  'member', 'T', null, null, false),
 ('$GX', '이름-GX',  '010-9000-0024', 'gx@th.example',  'member', 'T', null, null, false),
 ('$G4', '이름-G4',  '010-9000-0025', 'g4@th.example',  'member', 'T', null, null, false);
insert into public.restaurants(id, name, guest_seat_allowed, repurchase_day) values ('$RA','A', true, 90), ('$RB','B', false, 0), ('$RC','C', false, 0);
insert into public.visit_tier_rules(restaurant_id, repeat_min, regular_min) values ('*', 1, 3), ('$RC', 2, 5);
insert into public.admin_grants(user_id, rest_id, status) values ('$PT','$RA','approved'), ('$PB','$RA','approved'), ('$PP','$RB','pending'), ('$PS','$RB','suspended');
insert into public.ticket_products(id, rest_id, uploader_rest_id, rest_name, status, date, time, min_tier, audience, guest_open, guest_open_reason, guest_price, guest_seat_qty) values
 ('R_all',    '$RA', null, 'A', 'active', '2027.03.01', '18:00', null, null, false, null, null, 0),
 ('R_T',      '$RA', null, 'A', 'active', '2027.03.03', '18:00', 'T',  null, false, null, null, 0),
 ('R_M',      '$RA', null, 'A', 'active', '2027.03.04', '18:00', 'M',  null, false, null, null, 0),
 ('R_Tg',     '$RA', null, 'A', 'active', '2027.03.05', '18:00', 'T',  null, true, '게스트석 안내', 500000, 2),
 ('R_cM',     '$RA', null, 'A', 'active', '2027.03.06', '18:00', null, '{"mode":"conditions","tiers":["M"],"visit":[]}', false, null, null, 0),
 ('R_cT',     '$RA', null, 'A', 'active', '2027.03.07', '18:00', null, '{"mode":"conditions","tiers":["T"]}', false, null, null, 0),
 ('R_cV',     '$RA', null, 'A', 'active', '2027.03.08', '18:00', null, '{"mode":"conditions","tiers":[],"visit":["repeat","regular"]}', false, null, null, 0),
 ('R_cF',     '$RA', null, 'A', 'active', '2027.03.09', '18:00', null, '{"mode":"conditions","visit":["first"]}', false, null, null, 0),
 ('R_cMV',    '$RA', null, 'A', 'active', '2027.03.10', '18:00', null, '{"mode":"conditions","tiers":["M"],"visit":["first"]}', false, null, null, 0),
 ('R_allow',  '$RA', null, 'A', 'active', '2027.03.11', '18:00', null, null, false, null, null, 0),
 ('R_block',  '$RA', null, 'A', 'active', '2027.03.12', '18:00', null, null, false, null, null, 0),
 ('R_both',   '$RA', null, 'A', 'active', '2027.03.13', '18:00', null, null, false, null, null, 0),
 ('R_B',      '$RB', null, 'B', 'active', '2027.03.14', '18:00', null, null, false, null, null, 0),
 ('R_Cv',     '$RC', null, 'C', 'active', '2027.03.15', '18:00', null, '{"mode":"conditions","visit":["repeat"]}', false, null, null, 0),
 ('R_past',   '$RA', null, 'A', 'soldout','2026.01.05', '18:00', null, null, false, null, null, 0),
 ('R_norest', null,  null, 'X', 'active', '2027.03.16', '18:00', null, '{"mode":"conditions","visit":["first"]}', false, null, null, 0),
 ('R_upl',    null, '$RA', 'A', 'active', '2027.03.17', '18:00', null, '{"mode":"conditions","visit":["regular"]}', false, null, null, 0),
 ('R_bad_str','$RA', null, 'A', 'active', '2027.03.18', '18:00', null, '"abc"', false, null, null, 0),
 ('R_bad_arr','$RA', null, 'A', 'active', '2027.03.19', '18:00', null, '[]', false, null, null, 0),
 ('R_bad_tiers','$RA', null, 'A', 'active', '2027.03.20', '18:00', null, '{"mode":"conditions","tiers":"M"}', false, null, null, 0),
 ('R_bad_mix','$RA', null, 'A', 'active', '2027.03.21', '18:00', null, '{"mode":"conditions","tiers":[1,null],"visit":{"a":1}}', false, null, null, 0),
 ('R_bad_mode','$RA', null, 'A', 'active', '2027.03.22', '18:00', null, '{"mode":5}', false, null, null, 0),
 ('R_bad_null','$RA', null, 'A', 'active', '2027.03.23', '18:00', null, 'null', false, null, null, 0),
 ('R_pend',   '$RA', null, 'A', 'pending','2027.03.24', '18:00', null, null, false, null, null, 0),
 ('P1a',      '$RA', null, 'A', 'active', '2027.04.01', '18:00', null, null, false, null, null, 0),
 ('P1b',      '$RA', null, 'A', 'active', '2027.04.02', '18:00', null, null, false, null, null, 0),
 ('P2a',      '$RA', null, 'A', 'active', '2027.04.03', '18:00', null, null, false, null, null, 0),
 ('P2b',      '$RA', null, 'A', 'active', '2027.04.04', '18:00', null, null, false, null, null, 0),
 ('P3a',      '$RA', null, 'A', 'active', '2027.04.05', '18:00', null, null, false, null, null, 0),
 ('P3b',      '$RB', null, 'B', 'active', '2027.04.06', '18:00', null, null, false, null, null, 0),
 ('G_r1',     '$RB', null, 'B', 'active', '2027.05.01', '18:00', null, null, false, null, null, 0),
 ('G_r2',     '$RB', null, 'B', 'active', '2027.05.02', '18:00', null, null, false, null, null, 0),
 ('G_pk',     '$RB', null, 'B', 'active', '2027.05.03', '18:00', null, null, false, null, null, 0),
 ('G_pk2',    '$RB', null, 'B', 'active', '2027.05.04', '18:00', null, null, false, null, null, 0),
 ('H_rep',    '$RA', null, 'A', 'active', '2027.02.20', '18:00', null, null, false, null, null, 0);
insert into public.ticket_packages(id, title, status, rounds) values ('PK1','패키지1','active','{P1a,P1b}'), ('PK2','패키지2','unlinked','{P2a,P2b}'),
 ('PK3','패키지3','active','{P3a,P3b}'), ('PKG','패키지G','active','{G_pk,G_pk2}');
insert into public.ticket_package_rounds(ticket_product_id, package_id, sort) values ('P1a','PK1',0), ('P1b','PK1',1), ('P2a','PK2',0), ('P2b','PK2',1),
 ('P3a','PK3',0), ('P3b','PK3',1), ('G_pk','PKG',0), ('G_pk2','PKG',1);
insert into public.ticket_access_lists(ticket_id, user_id, access_type) values
 ('R_allow','$T','allow'), ('R_both','$T','allow'), ('R_both','$M','allow'),
 ('R_block','$T','block'), ('R_both','$T','block'), ('R_past','$T','block'), ('R_all','$PT','block'),
 ('R_B','$PT','block'), ('R_B','$PP','block'), ('R_B','$PS','block'), ('P1b','$T','block'), ('P2b','$T','block');
insert into public.member_bans(user_id, reason, until) values
 ('$BAN','사유-비밀-BAN', null), ('$PB','사유-비밀-PB', null),
 ('$BEX','사유-비밀-BEX', (now() at time zone 'Asia/Seoul')::date - 1),
 ('$BT', '사유-비밀-BT',  (now() at time zone 'Asia/Seoul')::date);
-- 방문 기록(회차 연결 없는 옛 행 모양 — 가드가 보지 않는다): REG 는 A 매장 3회(+취소 1 = 안 셈) · C 매장 2회 / REP 는 A 매장 1회(예약 요청 쪽) · C 매장 1회 / M 은 취소된 1회뿐
insert into public.tickets(user_id, restaurant_id, status, purchase_id, visit_status) values
 ('$REG','$RA','active','OLD-reg-1','attended'), ('$REG','$RA','active','OLD-reg-2','attended'), ('$REG','$RA','active','OLD-reg-3','attended'),
 ('$REG','$RA','cancelled','OLD-reg-4','attended'), ('$REG','$RC','active','OLD-reg-5','attended'), ('$REG','$RC','active','OLD-reg-6','attended'),
 ('$REP','$RC','active','OLD-rep-1','attended'), ('$M','$RA','cancelled','OLD-m-1','attended');
insert into public.reservation_requests(user_id, status, venue_id, visit_status) values ('$REP','confirmed','$RA','attended'), ('$T','cancelled','$RA','attended');
-- 대조용: 라이브 taam_ticket_visible 원문을 다른 이름으로 한 벌 더 · 마이그레이션 전의 답(전 회차 × 전 회원 · 서버로 물음)
create schema th_ref;
create table th_ref.names(uid uuid primary key, label text);
insert into th_ref.names values ('$SU','SU'),('$M','M'),('$MX','MX'),('$T','T'),('$A','A'),('$N_','N'),('$PT','PT'),('$BAN','BAN'),('$BEX','BEX'),('$REG','REG'),
 ('$PB','PB'),('$BT','BT'),('$PP','PP'),('$PS','PS'),('$REP','REP'),('$DEL','DEL'),('$TST','TST'),('$NP','NP'),('$GH','GH'),('$G1','G1'),('$G2','G2'),('$G3','G3'),('$GX','GX'),('$G4','G4');
SQL
  sed 's/public\.taam_ticket_visible(/th_ref.live_visible(/' $FX/taam_ticket_visible.sql | { echo "set check_function_bodies = off;"; cat; } | $P >/dev/null || { echo "REF FN FAIL"; exit 1; }
  $P -c "create table th_ref.before as select tp.id as tid, n.uid, public.taam_ticket_visible(tp.id, n.uid) as v from public.ticket_products tp cross join th_ref.names n" >/dev/null || { echo "REF FAIL"; exit 1; }
}

build $DB
PG="psql $H -U postgres -d $DB -At"
AP="psql $H -U taam_t_authn -d $DB -At -v VERBOSITY=verbose"
q(){ $PG -c "$1" 2>&1 | tail -1; }
ses(){ # ses <anon|service|svcnoclaim|uid> <commit|rollback> "<sql>" — 앱 세션(트랜잭션 하나)
  local pre
  case "$1" in
    anon)       pre="set local role anon;";;
    service)    pre="set local role service_role; set local request.jwt.claims = '{\"role\":\"service_role\"}';";;
    svcnoclaim) pre="set local role service_role;";;
    *)          pre="set local role authenticated; set local taam.uid = '$1';";;
  esac
  $AP -c "begin; $pre $3; $2;" 2>&1
}
st(){   if echo "$1" | grep -q 'ERROR:'; then echo "$1" | grep -m1 'ERROR:' | sed -E 's/^.*ERROR: +([0-9A-Z]{5}): .*$/\1/'; else echo OK; fi; }
msg(){  echo "$1" | grep -m1 'ERROR:' | sed -E 's/^.*ERROR: +[0-9A-Z]{5}: +//'; }
code(){ # 오류면 'SQLSTATE:코드낱말' (메시지 맨 앞의 대문자 낱말 · 없으면 SQLSTATE: 뿐) · 아니면 OK
  if echo "$1" | grep -q 'ERROR:'; then echo "$(st "$1"):$(msg "$1" | sed -E 's/^([A-Z_]*).*$/\1/')"; else echo OK; fi; }
val(){  if echo "$1" | grep -q 'ERROR:'; then code "$1"; else echo "$1" | tail -1; fi; }
rpc(){  # rpc <who> <commit|rollback> "<함수 호출>" "<r 로 쓴 식>" → 값 또는 오류 코드
  val "$(ses "$1" "$2" "select $4 from (select $3 as r) s")"; }
why(){  q "select coalesce(public._taam_ticket_rule_why($1, $2, $3), 'ok')"; }          # why "'R'" "'uid'" false
hwhy(){ q "select coalesce(public._taam_ticket_hide_why('$1', '$2'), 'ok')"; }
hold(){ # hold <세션 uid> <회차> [주인=세션] [매장=RA] [구매 id] — 회원 앱과 같은 문장(PAYH- 홀드)
  val "$(ses "$1" rollback "insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price) values ('${3:-$1}','${4:-$RA}','$2','2027.03.01','hold','${5:-PAYH-$2-x}', 0) returning status")"; }
srv(){  # srv <주인> <회차> <구매 id> [상태=active] — Edge(service_role) 의 INSERT(카드 확정 폴백·운영 행)
  val "$(ses service rollback "insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price) values ('$1','$RA','$2', null,'${4:-active}','$3', 1000) returning status")"; }
mine(){ val "$(ses "$1" rollback "select public.taam_my_hidden_tickets()::text")"; }
mig(){  psql -h /tmp -X -U postgres -d "${2:-$DB}" -v ON_ERROR_STOP=1 --single-transaction -f $MIG > "$1" 2>&1; echo $?; }
OUT=$(mktemp -d)

echo "── 0. 픽스처 = 라이브 원문"
BAD=""; CNT=0
while IFS=$'\t' read -r name want; do
  CNT=$((CNT+1)); got=$(q "select md5(prosrc) from pg_proc where pronamespace='public'::regnamespace and proname='$name'")
  [ "$got" = "$want" ] || BAD="$BAD $name"
done < $FX/_md5_live.tsv
ok "라이브 함수 원문 ${CNT}개 — 올린 본문의 md5 가 라이브 값과 같다" "" "$BAD"
ok "tickets BEFORE INSERT 트리거(라이브 이름 순)" "trg_taam_guard_ticket_hidden_round,trg_taam_guard_ticket_insert,trg_taam_guard_ticket_rest_pin,trg_taam_guard_ticket_round_open,trg_taam_guard_ticket_tier" \
  "$(q "select string_agg(tgname, ',' order by tgname collate \"C\") from pg_trigger where tgrelid='public.tickets'::regclass and not tgisinternal and (tgtype & 2) <> 0 and (tgtype & 4) <> 0")"

echo "── 0-1. [이전] 마이그레이션 전 — 지금 라이브의 모양(이 검사들이 뒤에서 뒤집힌다)"
ok "[이전] 이용 제한된 회원도 홀드를 잡는다(서버가 안 막는다)" hold "$(hold $BAN R_all)"
ok "[이전] 차단 명단의 회원도 홀드를 잡는다" hold "$(hold $T R_block)"
ok "[이전] 회원이 자기 제한 줄(사유)을 읽는다" "사유-비밀-BAN" "$(val "$(ses $BAN rollback "select reason from public.member_bans")")"
ok "[이전] 회원이 자기 차단 줄을 읽는다" "5" "$(val "$(ses $T rollback "select count(*) from public.ticket_access_lists where access_type = 'block'")")"
ok "[이전] 승인 파트너가 자기 매장 회차 명단에 줄을 넣는다(added_by 는 보낸 값 그대로)" "$SU" "$(val "$(ses $PT rollback "insert into public.ticket_access_lists(ticket_id, user_id, access_type, added_by) values ('R_all','$M','block','$SU') returning added_by")")"
ok "[이전] 비로그인이 남의 uid 로 규칙을 묻는다(taam_ticket_visible)" "f" "$(val "$(ses anon rollback "select public.taam_ticket_visible('R_all', '$BAN')")")"
ok "[이전] 비로그인이 전용 명단이 걸린 회차 id 를 받는다" "2" "$(val "$(ses anon rollback "select count(*) from public.ticket_ids_with_allowlist()")")"
ok "[이전] 비로그인이 남의 방문 횟수·등급을 읽는다(auth.uid() null 이 검사를 비켜 간다)" "3/regular" "$(val "$(ses anon rollback "select public.taam_visit_count('$REG','$RA') || '/' || public.taam_visit_tier('$REG','$RA')")")"
ok "[이전] 비로그인이 user_can_see_ticket 으로 회차마다 전용 명단 유무를 안다(false = 전용 명단)" "t/f/f" "$(val "$(ses anon rollback "select public.user_can_see_ticket('R_all')::text::char(1) || '/' || public.user_can_see_ticket('R_allow')::text::char(1) || '/' || public.user_can_see_ticket('R_both')::text::char(1)")")"

echo "── A. 설치 · 교체 가드"
VC_ACL0=$(q "select coalesce(proacl::text, '') from pg_proc where oid = 'public.taam_visit_count(uuid,text)'::regprocedure")
ok "첫 실행 — psql --single-transaction 성공" 0 "$(mig $OUT/run1.txt)"
ok "첫 실행 — ❌ 0 · ⚠ 0" "0/0" "$(grep -c '❌' $OUT/run1.txt)/$(grep -c '⚠' $OUT/run1.txt)"
ok "첫 실행 — 포장으로 교체 · 재구매 대상 덧댐 · 방문 횟수 교체(알림 줄)" "1/1/1" "$(grep -c 'taam_ticket_visible — 포장으로 교체' $OUT/run1.txt)/$(grep -c 'taam_repurchase_release_targets — 덧댐' $OUT/run1.txt)/$(grep -c 'taam_visit_count — 방문 후 반환 포함 판으로 교체' $OUT/run1.txt)"
ok "taam_visit_count — 셈 한 곳을 부르는 판(plpgsql · 정의자 · stable · 호출자 검사 + 비로그인은 서버만) · 권한: 비로그인 거둠 · 로그인·service_role 그대로" "plpgsql/t/s/t/t/t/f/t/t" "$(q "select l.lanname::text || '/' || p.prosecdef::text::char(1) || '/' || p.provolatile::text || '/' || (p.prosrc like '%return public._taam_visit_count_raw(p_user, p_restaurant)%')::text::char(1) || '/' || (p.prosrc like '%taam_can_mark_visit(p_restaurant)%')::text::char(1) || '/' || (p.prosrc like '%_taam_fee_caller_ok()%')::text::char(1) || '/' || has_function_privilege('anon', p.oid, 'execute')::text::char(1) || '/' || has_function_privilege('authenticated', p.oid, 'execute')::text::char(1) || '/' || has_function_privilege('service_role', p.oid, 'execute')::text::char(1) from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = 'public.taam_visit_count(uuid,text)'::regprocedure")"
ok "  (이전 ACL 기록용) 마이그레이션 전 taam_visit_count 는 비로그인에게 열려 있었다" "t" "$(echo "$VC_ACL0" | grep -q 'anon=X' && echo t)"
ok "[수정1 R4-1] 첫 실행 — 파트너 조회 셋(_taam_pt_row · taam_partner_member · taam_partner_reservations)을 아는 판에서 고침" "3" "$(grep -c -E '파트너 조회 (_taam_pt_row|taam_partner_member|taam_partner_reservations) — patched' $OUT/run1.txt)"
ok "taam_ticket_visible 이 포장(sql · 정의자 · stable)" "sql/t/s/t" "$(q "select l.lanname::text || '/' || p.prosecdef::text::char(1) || '/' || p.provolatile::text || '/' || (p.prosrc like '%_taam_ticket_rule(p_ticket_id, p_user, true)%')::text::char(1) from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = 'public.taam_ticket_visible(text,uuid)'::regprocedure")"
ok "재구매 대상 함수에 숨김 줄이 정확히 한 번 · 나머지 본문은 라이브 그대로" "1/t" "$(q "select (length(prosrc) - length(replace(prosrc, '_taam_ticket_hidden_for(tk.tid, k.user_id)', ''))) / length('_taam_ticket_hidden_for(tk.tid, k.user_id)') || '/' || (md5(regexp_replace(prosrc, E'      and not public\\\\._taam_ticket_hidden_for[^\\n]*\\n', '')) = '7bdbb0c17399441d7c6e1af121e400f5')::text::char(1) from pg_proc where proname = 'taam_repurchase_release_targets'")"
ok "건드리지 않은 라이브 함수 8개 — md5 그대로" "" "$(BAD=""; for n in _taam_seat_visited_return taam_visit_tier taam_is_banned taam_can_manage_ticket_as can_manage_ticket_access taam_ticket_audience_count user_can_see_ticket ticket_ids_with_allowlist; do w=$(grep -P "^$n\t" $FX/_md5_live.tsv | cut -f2); g=$(q "select md5(prosrc) from pg_proc where pronamespace='public'::regnamespace and proname='$n'"); [ "$g" = "$w" ] || BAD="$BAD $n"; done; echo "$BAD")"
SNAP1=$(q "select md5(string_agg(p.proname || md5(p.prosrc) || coalesce(p.proacl::text, ''), ',' order by p.proname, p.oid)) from pg_proc p where p.pronamespace='public'::regnamespace")
ok "[수정2 RULE-3] 첫 실행 — 대관 게스트 시트(taam_kashikiri_import_teams)를 아는 판에서 고침" "1" "$(grep -c '대관 게스트 시트 taam_kashikiri_import_teams — patched' $OUT/run1.txt)"
ok "두 번째 실행 — 성공 · ❌ 0 · ⚠ 0" "0/0/0" "$(mig $OUT/run2.txt)/$(grep -c '❌' $OUT/run2.txt)/$(grep -c '⚠' $OUT/run2.txt)"
ok "[수정1 R4-1] 두 번째 실행 — 파트너 조회 셋은 「already」" "3" "$(grep -c -E '파트너 조회 .* — already' $OUT/run2.txt)"
ok "두 번째 실행 — 「이미」로 지나간다(포장 · 덧댐 · 방문 횟수)" "1/1/1" "$(grep -c 'taam_ticket_visible — 이미 포장' $OUT/run2.txt)/$(grep -c 'taam_repurchase_release_targets — 이미 덧댐' $OUT/run2.txt)/$(grep -c 'taam_visit_count — 이미 방문 후 반환 포함 판' $OUT/run2.txt)"
ok "두 번째 실행 뒤 — 함수 본문·권한이 한 글자도 안 바뀜" "$SNAP1" "$(q "select md5(string_agg(p.proname || md5(p.prosrc) || coalesce(p.proacl::text, ''), ',' order by p.proname, p.oid)) from pg_proc p where p.pronamespace='public'::regnamespace")"
ok "두 번째 실행 뒤 — 정책·트리거가 겹쳐 생기지 않음" "1/1/1/1" "$(q "select (select count(*) from pg_policy where polrelid='public.ticket_access_lists'::regclass) || '/' || (select count(*) from pg_policy where polrelid='public.member_bans'::regclass) || '/' || (select count(*) from pg_trigger where tgname='trg_taam_guard_ticket_seeable') || '/' || (select count(*) from pg_trigger where tgname='trg_taam_tal_log')")"
# 모르는 판 — 다른 DB 에서: 두 함수 본문을 한 글자씩 바꿔 두고 돌린다
build $DBU
PU="psql $H -U postgres -d $DBU -At"
$PU -c "do \$\$ declare d text; begin
  d := pg_get_functiondef('public.taam_ticket_visible(text,uuid)'::regprocedure); execute replace(d, 'return false; end if;' || E'\n\n  -- ', 'return false; end if;' || E'\n  -- 손본 판\n  -- ');
  d := pg_get_functiondef('public.taam_repurchase_release_targets(text)'::regprocedure); execute replace(d, 'return query', '-- 손본 판' || E'\n  return query');
  d := pg_get_functiondef('public.taam_partner_member(text,uuid)'::regprocedure); execute replace(d, 'v_related := ', '-- 손본 판' || E'\n  v_related := ');
end \$\$" >/dev/null 2>&1
UV=$($PU -c "select md5(prosrc) from pg_proc where proname='taam_ticket_visible'"); UR=$($PU -c "select md5(prosrc) from pg_proc where proname='taam_repurchase_release_targets'")
ok "(모르는 판) 준비 — 두 본문의 md5 가 라이브 값이 아니다" "t/t" "$([ "$UV" != 6988cb6bb0223851c3be75378812fdd2 ] && echo t)/$([ "$UR" != 7bdbb0c17399441d7c6e1af121e400f5 ] && echo t)"
ok "(모르는 판) 설치는 성공한다" 0 "$(mig $OUT/unk.txt $DBU)"
ok "(모르는 판) 두 함수 본문은 그대로" "$UV/$UR" "$($PU -c "select md5(prosrc) from pg_proc where proname='taam_ticket_visible'")/$($PU -c "select md5(prosrc) from pg_proc where proname='taam_repurchase_release_targets'")"
ok "(모르는 판) 확인 표 — ❌ 0 · ②·⑧ 이 ⚠" "0/1/1" "$(grep -c '❌' $OUT/unk.txt)/$(grep '② ' $OUT/unk.txt | grep -c '⚠ 모르는 판')/$(grep '⑧ ' $OUT/unk.txt | grep -c '⚠ 모르는 판')"
ok "[수정1 R4-1] (모르는 판) 손본 taam_partner_member 는 그대로 · ⑰ 이 ⚠ 로 그 이름을 말한다 · 나머지 둘은 고친다" "t/1/1/2" "$($PU -c "select (prosrc like '%손본 판%' and prosrc not like '%TICKET_HIDE_20261120%')::text::char(1) from pg_proc where proname='taam_partner_member'")/$(grep '⑰' $OUT/unk.txt | grep -c '⚠.*taam_partner_member')/$(grep -c 'taam_partner_member — unknown:' $OUT/unk.txt)/$($PU -c "select count(*) from pg_proc where proname in ('_taam_pt_row','taam_partner_reservations') and prosrc like '%TICKET_HIDE_20261120%'")"
ok "(모르는 판) 그래도 숨김·구매 가드는 새 규칙으로 돈다 — 제한 회원 홀드 거절" "P0001:TICKET_NOT_AVAILABLE" "$(val "$(psql $H -U taam_t_authn -d $DBU -At -v VERBOSITY=verbose -c "begin; set local role authenticated; set local taam.uid = '$BAN'; insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$BAN','$RA','R_all','hold','PAYH-u', 0); rollback;" 2>&1)")"
ok "(모르는 판) 그 함수들도 로그인 세션에서 직접 못 부른다(권한은 거둔다)" "42501" "$(st "$(psql $H -U taam_t_authn -d $DBU -At -v VERBOSITY=verbose -c "begin; set local role authenticated; set local taam.uid = '$T'; select public.taam_ticket_visible('R_all', '$BAN'); rollback;" 2>&1)")"
# 의존 객체가 없으면 아무것도 안 바꾼다
build $DBB
PB_="psql $H -U postgres -d $DBB -At"
$PB_ -c "drop table public.ticket_package_rounds" >/dev/null 2>&1
SNAPB=$($PB_ -c "select md5(string_agg(p.proname || md5(p.prosrc), ',' order by p.proname, p.oid)) || (select count(*) from pg_policy) || (select count(*) from pg_trigger where not tgisinternal) from pg_proc p where p.pronamespace='public'::regnamespace")
ok "(의존 없음) 표 하나가 없으면 실패한다(0 아님) · 이유를 말한다" "3/1" "$(mig $OUT/brk.txt $DBB)/$(grep -c '의존 객체가 없습니다.*ticket_package_rounds' $OUT/brk.txt)"
ok "(의존 없음) 아무것도 안 바뀜(함수·정책·트리거 · note 칸 · 감사 표)" "$SNAPB/0/f" "$($PB_ -c "select md5(string_agg(p.proname || md5(p.prosrc), ',' order by p.proname, p.oid)) || (select count(*) from pg_policy) || (select count(*) from pg_trigger where not tgisinternal) from pg_proc p where p.pronamespace='public'::regnamespace")/$($PB_ -c "select count(*) from information_schema.columns where table_name='ticket_access_lists' and column_name='note'")/$($PB_ -c "select (to_regclass('public.ticket_hide_log') is not null)::text::char(1)")"

echo "── B. 규칙 (_taam_ticket_rule_why — NULL 은 ok 로 적는다)"
ok "제한 없음: 일반 회차 × T·M·A·등급 없음 → ok" "ok/ok/ok/ok" "$(why "'R_all'" "'$T'" false)/$(why "'R_all'" "'$M'" false)/$(why "'R_all'" "'$A'" false)/$(why "'R_all'" "'$N_'" false)"
ok "이용 제한 무기한 → ban" ban "$(why "'R_all'" "'$BAN'" false)"
ok "이용 제한 기한이 어제까지 → 풀림(ok) / 오늘까지 → 아직 제한(ban)" "ok/ban" "$(why "'R_all'" "'$BEX'" false)/$(why "'R_all'" "'$BT'" false)"
ok "차단 명단: 명단의 T → block / 명단 밖 M → ok" "block/ok" "$(why "'R_block'" "'$T'" false)/$(why "'R_block'" "'$M'" false)"
ok "전용 명단: 명단의 T → ok / 명단 밖 M·A → allow_other" "ok/allow_other/allow_other" "$(why "'R_allow'" "'$T'" false)/$(why "'R_allow'" "'$M'" false)/$(why "'R_allow'" "'$A'" false)"
ok "옛 두 줄(전용+차단)이 같이 걸린 T → block(차단이 이긴다) · 전용만 걸린 M → ok" "block/ok" "$(why "'R_both'" "'$T'" false)/$(why "'R_both'" "'$M'" false)"
ok "제한이 명단보다 먼저: 제한 회원 × 전용 명단 회차 → ban" ban "$(why "'R_allow'" "'$BAN'" false)"
ok "슈퍼어드민: 전용 명단 밖 · 조건 회차 · 매장 없는 회차 → ok" "ok/ok/ok" "$(why "'R_allow'" "'$SU'" false)/$(why "'R_cV'" "'$SU'" false)/$(why "'R_norest'" "'$SU'" false)"
ok "승인 파트너(A 매장): 자기 매장 회차에선 차단 줄이 안 닿는다(ok) / 남의 매장 회차에선 block" "ok/block" "$(why "'R_all'" "'$PT'" false)/$(why "'R_B'" "'$PT'" false)"
ok "제한된 승인 파트너: 자기 매장 ok / 남의 매장 ban / 업로더 매장으로 이어진 회차도 관리자(ok)" "ok/ban/ok" "$(why "'R_all'" "'$PB'" false)/$(why "'R_B'" "'$PB'" false)/$(why "'R_upl'" "'$PB'" false)"
ok "승인 대기·정지 권한은 관리자가 아니다 — 그 매장 회차의 차단 줄이 닿는다" "block/block" "$(why "'R_B'" "'$PP'" false)/$(why "'R_B'" "'$PS'" false)"
ok "없는 회차 · null 회차 → no_ticket(슈퍼어드민도 · 두 모드 다)" "no_ticket/no_ticket/no_ticket/no_ticket" "$(why "'NOPE'" "'$T'" false)/$(why "null" "'$T'" false)/$(why "'NOPE'" "'$SU'" true)/$(why "null" "null" true)"
ok "null uid: 일반 회차 ok · 전용 명단 allow_other · 등급 조건 audience_tier — 예외 없음" "ok/allow_other/audience_tier" "$(why "'R_all'" "null" false)/$(why "'R_allow'" "null" false)/$(why "'R_cM'" "null" false)"
ok "프로필 없는 uid(auth 에만 있음 · 어디에도 없음): 일반 ok · 등급 조건 audience_tier" "ok/audience_tier/ok/audience_tier" "$(why "'R_all'" "'$NP'" false)/$(why "'R_cM'" "'$NP'" false)/$(why "'R_all'" "'$GH'" false)/$(why "'R_cT'" "'$GH'" false)"
ok "공개 대상 등급 [M]: M ok · 만료된 M → 숨김(실효 T) · T · A · 등급 없음 → audience_tier" "ok/audience_tier/audience_tier/audience_tier/audience_tier" "$(why "'R_cM'" "'$M'" false)/$(why "'R_cM'" "'$MX'" false)/$(why "'R_cM'" "'$T'" false)/$(why "'R_cM'" "'$A'" false)/$(why "'R_cM'" "'$N_'" false)"
ok "공개 대상 등급 [T]: M → 숨김 · 만료된 M ok(실효 T) · T ok · A · 등급 없음 → 숨김" "audience_tier/ok/ok/audience_tier/audience_tier" "$(why "'R_cT'" "'$M'" false)/$(why "'R_cT'" "'$MX'" false)/$(why "'R_cT'" "'$T'" false)/$(why "'R_cT'" "'$A'" false)/$(why "'R_cT'" "'$N_'" false)"
ok "방문 조건 [재방문·단골] · 기본 문턱(1·3): 3회 REG ok · 1회(예약 요청 쪽) REP ok · 0회 T 숨김 · 취소된 1회뿐인 M 숨김" "ok/ok/audience_visit/audience_visit" "$(why "'R_cV'" "'$REG'" false)/$(why "'R_cV'" "'$REP'" false)/$(why "'R_cV'" "'$T'" false)/$(why "'R_cV'" "'$M'" false)"
ok "방문 조건 [첫 방문]: T ok · REG·REP 숨김" "ok/audience_visit/audience_visit" "$(why "'R_cF'" "'$T'" false)/$(why "'R_cF'" "'$REG'" false)/$(why "'R_cF'" "'$REP'" false)"
ok "방문 조건 [재방문] · 매장별 문턱(C 매장 2·5): 2회 REG ok · 1회 REP 는 그 매장에선 첫 방문 → 숨김" "ok/audience_visit" "$(why "'R_Cv'" "'$REG'" false)/$(why "'R_Cv'" "'$REP'" false)"
ok "등급+방문 조건 [M]·[첫 방문]: M ok · M 이지만 재방문인 REP → audience_visit · T → audience_tier(등급이 먼저)" "ok/audience_visit/audience_tier" "$(why "'R_cMV'" "'$M'" false)/$(why "'R_cMV'" "'$REP'" false)/$(why "'R_cMV'" "'$T'" false)"
ok "매장이 없는 회차의 방문 조건 → 누구에게나 audience_visit / 업로더 매장으로 이어진 회차는 그 매장 기준(REG ok · T 숨김)" "audience_visit/ok/audience_visit" "$(why "'R_norest'" "'$T'" false)/$(why "'R_upl'" "'$REG'" false)/$(why "'R_upl'" "'$T'" false)"
ok "깨진 audience(글자·배열·tiers 가 글자·mode 가 숫자·JSON null) → 조건 없음(ok) · 예외 없음" "ok/ok/ok/ok/ok" "$(why "'R_bad_str'" "'$T'" false)/$(why "'R_bad_arr'" "'$T'" false)/$(why "'R_bad_tiers'" "'$T'" false)/$(why "'R_bad_mode'" "'$T'" false)/$(why "'R_bad_null'" "'$T'" false)"
ok "깨진 audience(tiers 에 숫자·null · visit 가 객체) → 등급 조건은 아무도 못 맞춤(audience_tier) · 예외 없음" "audience_tier/audience_tier" "$(why "'R_bad_mix'" "'$T'" false)/$(why "'R_bad_mix'" "null" true)"
ok "승인 대기 회차도 규칙은 답한다(상태는 이 규칙 몫이 아니다)" ok "$(why "'R_pend'" "'$T'" false)"
ok "p_with_tier — M 전용 회차 × T: 포함이면 tier · 제외면 ok(숨기지 않고 잠근다)" "tier/ok" "$(why "'R_M'" "'$T'" true)/$(why "'R_M'" "'$T'" false)"
ok "p_with_tier — M 전용 × M · 만료된 M(원래 등급으로 본다 = 라이브 그대로) → ok" "ok/ok" "$(why "'R_M'" "'$M'" true)/$(why "'R_M'" "'$MX'" true)"
ok "p_with_tier — T 회차 × 게스트 A · 등급 없음: 포함이면 tier · 제외면 ok" "tier/ok/tier/ok" "$(why "'R_T'" "'$A'" true)/$(why "'R_T'" "'$A'" false)/$(why "'R_T'" "'$N_'" true)/$(why "'R_T'" "'$N_'" false)"
ok "p_with_tier — 게스트석 열린 T 회차 × 게스트 A: 포함이면 tier · 제외면 ok(게스트석 구매를 가로막지 않는다)" "tier/ok" "$(why "'R_Tg'" "'$A'" true)/$(why "'R_Tg'" "'$A'" false)"
ok "p_with_tier — null 은 제외 모드로 본다" ok "$(why "'R_M'" "'$T'" null)"
ok "_taam_ticket_rule = (사유 없음)" "t/f/f" "$(q "select public._taam_ticket_rule('R_all', '$T', false)")/$(q "select public._taam_ticket_rule('R_block', '$T', false)")/$(q "select public._taam_ticket_rule('NOPE', '$T', false)")"
ok "숨김 사유: 살아 있는 패키지의 형제가 숨겨지면 package · 풀린 패키지는 확장 없음 · 직접 사유가 먼저" "package/block/ok/block" "$(hwhy P1a $T)/$(hwhy P1b $T)/$(hwhy P2a $T)/$(hwhy P2b $T)"
ok "숨김 사유: 제한된 파트너 — 남의 매장 형제가 숨겨지면 자기 매장 회차도 package" "package/ban" "$(hwhy P3a $PB)/$(hwhy P3b $PB)"
ok "_taam_ticket_hidden_for — 형제가 안 숨겨진 회원에겐 패키지 회차가 보인다 · 없는 회차는 hidden" "f/t/t" "$(q "select public._taam_ticket_hidden_for('P1a', '$M')")/$(q "select public._taam_ticket_hidden_for('P1a', '$T')")/$(q "select public._taam_ticket_hidden_for('NOPE', '$M')")"
echo "── B-1. taam_ticket_visible(포장) vs 라이브 원문 — 전 회차 × 전 회원(+프로필 없는 uid 둘)"
ok "달라진 답은 고친 두 가지뿐: (a) 프로필 없는 uid 가 등급 조건을 통과하던 것 (b) 만료된 M 을 M 으로 보던 것" \
  "R_bad_mix×GH,R_bad_mix×NP,R_cM×GH,R_cM×MX,R_cM×NP,R_cMV×GH,R_cMV×MX,R_cMV×NP,R_cT×GH,R_cT×MX,R_cT×NP" \
  "$(q "select string_agg(b.tid || '×' || n.label, ',' order by b.tid collate \"C\", n.label collate \"C\") from th_ref.before b join th_ref.names n on n.uid = b.uid where b.v is distinct from public.taam_ticket_visible(b.tid, b.uid)")"
ok "  그 방향: 프로필 없는 uid 는 통과 → 숨김 · 만료된 M 은 [M] 통과 → 숨김, [T] 숨김 → 통과" "t→f,t→f,t→f,f→t" \
  "$(q "select string_agg(b.v::text::char(1) || '→' || public.taam_ticket_visible(b.tid, b.uid)::text::char(1), ',' order by k.o) from (values ('R_cM','$NP',1),('R_cT','$GH',2),('R_cM','$MX',3),('R_cT','$MX',4)) k(tid, uid, o) join th_ref.before b on b.tid = k.tid and b.uid = k.uid::uuid")"
ok "  비교한 쌍 수(회차 × uid)" "$(q "select (select count(*) from public.ticket_products) * (select count(*) from th_ref.names)")" "$(q "select count(*) from th_ref.before")"

echo "── C. 방문 등급 — 호출자 검사 없는 안쪽 식"
ok "_taam_visit_tier_raw = taam_visit_tier — 전 회원 × (매장 셋 · '*' · 없는 매장) (서버로 물음)" "0" \
  "$(q "select count(*) from th_ref.names n cross join (select id::text as r from public.restaurants union all select '*' union all select 'nope') x where public._taam_visit_tier_raw(n.uid, x.r) is distinct from public.taam_visit_tier(n.uid, x.r)")"
ok "  값: REG@A regular · REG@C repeat · REP@A repeat · REP@C first · T@A first · M@A first(취소된 방문은 안 셈)" "regular/repeat/repeat/first/first/first" \
  "$(q "select public._taam_visit_tier_raw('$REG','$RA') || '/' || public._taam_visit_tier_raw('$REG','$RC') || '/' || public._taam_visit_tier_raw('$REP','$RA') || '/' || public._taam_visit_tier_raw('$REP','$RC') || '/' || public._taam_visit_tier_raw('$T','$RA') || '/' || public._taam_visit_tier_raw('$M','$RA')")"
ok "  null uid · null 매장도 예외 없이 first" "first/first" "$(q "select public._taam_visit_tier_raw(null, '$RA') || '/' || public._taam_visit_tier_raw('$T', null)")"
# 🆕 2026-11-20 운영 결정 — 「방문 후 반환」도 방문 1회 (조기 반환 · 좌석 열기 · 방문 전 반환 = 0회). 한 트랜잭션 안에서 행을 넣고 되돌린다.
#   방문 후 반환은 티켓을 cancelled 로 쓴다(앱 _dmPersistBuyerChanges) — 종전 셈(attended · 취소 아님)에는 안 걸렸다.
vr(){ # vr "<extra_data jsonb>" "<status>" "<visit_status|null>" "<reservation_date>" [구매 id] → N 의 매장 B 방문 횟수 · 등급 · R_cV(매장 A '재방문·단골' 조건) 숨김 사유는 따로
  psql $H -U postgres -d $DB -At -c "begin; insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, visit_status, extra_data) values ('$N_','$RB','R_B','$4','$2','${5:-PAYH-vr}', 1000, $3, '$1'::jsonb); select public._taam_visit_count_raw('$N_','$RB') || '/' || public._taam_visit_tier_raw('$N_','$RB') || '/' || public.taam_visit_count('$N_','$RB') || '/' || public.taam_visit_tier('$N_','$RB'); rollback;" 2>&1 | tail -1; }
ok "방문 후 반환(처리일 > 방문일 · cancelled) = 1회 · 등급 repeat · taam_visit_count/taam_visit_tier 도 같다" "1/repeat/1/repeat" "$(vr '{"deposit_return":{"type":"returned","early":false,"seatOpened":false},"super_admin_processed_at":"2026-10-02T03:00:00Z"}' cancelled null 2026.10.01)"
ok "방문 후 반환(처리일 = 방문일 · KST) = 1회" "1/repeat/1/repeat" "$(vr '{"deposit_return":{"type":"returned"},"super_admin_processed_at":"2026-09-30T16:00:00Z"}' cancelled null 2026.10.01)"
ok "조기 반환(early · 좌석 유지 · 방문일 당일 처리여도) = 0회" "0/first/0/first" "$(vr '{"deposit_return":{"type":"returned","early":true},"super_admin_processed_at":"2026-10-01T03:00:00Z"}' active null 2026.10.01)"
ok "좌석 열기(seatOpened · 방문 뒤 처리여도) = 0회" "0/first/0/first" "$(vr '{"deposit_return":{"type":"returned","seatOpened":true},"super_admin_processed_at":"2026-10-05T03:00:00Z"}' cancelled null 2026.10.01)"
ok "방문 전 반환(처리일 < 방문일) = 0회 · 위약 환불(penalty) = 0회" "0/first/0/first|0/first/0/first" "$(vr '{"deposit_return":{"type":"returned"},"super_admin_processed_at":"2026-09-20T03:00:00Z"}' cancelled null 2026.10.01)|$(vr '{"deposit_return":{"type":"penalty"},"super_admin_processed_at":"2026-10-05T03:00:00Z"}' cancelled null 2026.10.01)"
ok "다녀온 기록(attended)이 먼저 — 방문 후 반환 + attended + 좌석 열기 표시여도 1회 · 한 행은 한 번만(attended + 반환)" "1/repeat/1/repeat|1/repeat/1/repeat" "$(vr '{"deposit_return":{"type":"returned","seatOpened":true},"super_admin_processed_at":"2026-10-05T03:00:00Z"}' cancelled "'attended'" 2026.10.01)|$(vr '{"deposit_return":{"type":"returned"},"super_admin_processed_at":"2026-10-05T03:00:00Z"}' active "'attended'" 2026.10.01)"
ok "초대 좌석(INV-)도 그 회원 소유 행이면 같다 · 이상한 extra_data(배열·글자) 에도 예외 없이 0" "1/repeat/1/repeat|0/first/0/first|0/first/0/first" "$(vr '{"inviteId":"x","deposit_return":{"type":"returned"},"super_admin_processed_at":"2026-10-05T03:00:00Z"}' cancelled null 2026.10.01 INV-abcdef12)|$(vr '[1,2]' cancelled null 2026.10.01)|$(vr '{"deposit_return":"returned"}' cancelled null 2026.10.01)"
ok "방문 후 반환 1회면 '재방문·단골' 조건 회차가 보이고(R_cV · 매장 A) 조기 반환이면 숨김" "ok|audience_visit" "$(psql $H -U postgres -d $DB -At -c "begin; insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, extra_data) values ('$N_','$RA','R_all','2026.10.01','cancelled','PAYH-vr2', 1000, '{\"deposit_return\":{\"type\":\"returned\"},\"super_admin_processed_at\":\"2026-10-05T03:00:00Z\"}'::jsonb); select coalesce(public._taam_ticket_hide_why('R_cV','$N_'), 'ok'); rollback;" 2>&1 | tail -1)|$(psql $H -U postgres -d $DB -At -c "begin; insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, extra_data) values ('$N_','$RA','R_all','2026.10.01','active','PAYH-vr3', 1000, '{\"deposit_return\":{\"type\":\"returned\",\"early\":true},\"super_admin_processed_at\":\"2026-10-01T03:00:00Z\"}'::jsonb); select coalesce(public._taam_ticket_hide_why('R_cV','$N_'), 'ok'); rollback;" 2>&1 | tail -1)"
# 🆕 수정 5차 RULE-1 — 노쇼로 기록된 예약을 방문일 뒤 「반환」해도 방문이 아니다(반환 판정 함수는 노쇼를 안 본다 · 화면 「노쇼는 방문이 아닙니다」)
ok "[수정5 RULE-1] 노쇼(no_show) + 방문일 뒤 「반환」(cancelled · 처리일 > 방문일) = 0회 · 노쇼만 = 0회 · 다녀옴(attended) + 반환은 그대로 1회" "0/first/0/first|0/first/0/first|1/repeat/1/repeat" "$(vr '{"deposit_return":{"type":"returned","returnAmt":750000,"agencyHeld":150000},"super_admin_processed_at":"2026-10-05T03:00:00Z"}' cancelled "'no_show'" 2026.10.01)|$(vr '{}' active "'no_show'" 2026.10.01)|$(vr '{"deposit_return":{"type":"returned"},"super_admin_processed_at":"2026-10-05T03:00:00Z"}' cancelled "'attended'" 2026.10.01)"
# 🆕 수정 6차 RULE-1b — 방문 취소(visit_status='cancelled' · 미리 안 온다고 한 손님)도 방문일 뒤 「반환」해도 방문이 아니다
ok "[수정6 RULE-1b] 방문 취소(cancelled) + 방문일 뒤 「반환」 = 0회 · 방문 취소만 = 0회 · 기록 없음(null) + 반환 = 1회 그대로" "0/first/0/first|0/first/0/first|1/repeat/1/repeat" "$(vr '{"deposit_return":{"type":"returned"},"super_admin_processed_at":"2026-10-05T03:00:00Z"}' cancelled "'cancelled'" 2026.10.01)|$(vr '{}' active "'cancelled'" 2026.10.01)|$(vr '{"deposit_return":{"type":"returned"},"super_admin_processed_at":"2026-10-05T03:00:00Z"}' cancelled null 2026.10.01)"
NSR="insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, visit_status, extra_data) values ('$N_','$RA','R_all','2026.10.01','cancelled','OLD-ns0', 900000, 'no_show', '{\"deposit_return\":{\"type\":\"returned\"},\"super_admin_processed_at\":\"2026-10-05T03:00:00Z\"}'::jsonb);"
nsh(){ psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $NSR set local session authorization taam_t_authn; set local role authenticated; set local taam.uid = '$N_'; insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$N_','$RA','$1','hold','PAYH-ns-$1', 0) returning status; rollback;" 2>&1; }
ok "[수정5 RULE-1] 노쇼 + 반환 회원: 숨김 사유 R_cV(재방문·단골) audience_visit · R_cF(첫 방문) 보임 · 구매 가드도 같다(R_cV 거절 · R_cF 홀드)" "audience_visit|ok|P0001:TICKET_NOT_AVAILABLE|hold" \
  "$(psql $H -U postgres -d $DB -At -c "begin; $NSR select coalesce(public._taam_ticket_hide_why('R_cV','$N_'), 'ok') || '|' || coalesce(public._taam_ticket_hide_why('R_cF','$N_'), 'ok'); rollback;" 2>&1 | tail -1)|$(val "$(nsh R_cV)")|$(val "$(nsh R_cF)")"
ok "[수정1 R3] 비로그인: taam_visit_count · taam_visit_tier 실행 불가(권한)" "42501/42501" "$(st "$(ses anon rollback "select public.taam_visit_count('$REG','$RA')")")/$(st "$(ses anon rollback "select public.taam_visit_tier('$REG','$RA')")")"
ok "[수정1 R3] 실행 권한을 다시 열어 둬도 본문이 비로그인을 거절한다(NULL 구멍) · 등급도 같은 검사를 지난다" "42501/42501" "$(st "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; grant execute on function public.taam_visit_count(uuid, text), public.taam_visit_tier(uuid, text) to anon; set local session authorization taam_t_authn; set local role anon; select public.taam_visit_count('$REG','$RA'); rollback;" 2>&1)")/$(st "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; grant execute on function public.taam_visit_count(uuid, text), public.taam_visit_tier(uuid, text) to anon; set local session authorization taam_t_authn; set local role anon; select public.taam_visit_tier('$REG','$RA'); rollback;" 2>&1)")"
ok "[수정1 R3] 로그인 없는 서버(SQL Editor · service_role claim)는 읽는다 · claim 없는 service_role 역할은 거절" "3/3/42501" "$(q "select public.taam_visit_count('$REG','$RA')")/$(val "$(ses service rollback "select public.taam_visit_count('$REG','$RA')")")/$(st "$(ses svcnoclaim rollback "select public.taam_visit_count('$REG','$RA')")")"
ok "taam_visit_count 호출자 검사는 그대로 — 회원 본인 ✓ · 남의 uid 42501 · 그 매장 승인 어드민 ✓" "0/42501/0" "$(val "$(ses $N_ rollback "select public.taam_visit_count('$N_','$RB')")")/$(st "$(ses $T rollback "select public.taam_visit_count('$N_','$RB')")")/$(val "$(ses $PT rollback "select public.taam_visit_count('$N_','$RA')")")"
# (c) 다른 회원 세션이 남의 uid 로 묻는 모양 — 직접 실행 권한은 없으니 이 트랜잭션 안에서만 열어 본다(되돌린다)
ok "라이브 원문: 다른 회원 세션이 남의 uid 로 방문 조건 회차를 물으면 예외(조회 권한)" "42501" \
  "$(st "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; grant usage on schema th_ref to authenticated; grant execute on function th_ref.live_visible(text, uuid) to authenticated; grant execute on function public.taam_is_banned(uuid), public.taam_can_manage_ticket_as(text, uuid) to authenticated; set local role authenticated; set local taam.uid = '$T'; select th_ref.live_visible('R_cV', '$REG'); rollback;" 2>&1)")"
ok "새 규칙: 같은 물음에 예외 없이 답한다(REG 는 단골 → ok · M 은 숨김)" "ok/audience_visit" \
  "$(psql $H -U postgres -d $DB -At -c "begin; grant execute on function public._taam_ticket_rule_why(text, uuid, boolean) to authenticated; set local role authenticated; set local taam.uid = '$T'; select coalesce(public._taam_ticket_rule_why('R_cV', '$REG', false), 'ok') || '/' || coalesce(public._taam_ticket_rule_why('R_cV', '$M', false), 'ok'); rollback;" 2>&1 | tail -1)"

echo "── D. 구매 가드 (라이브 가드 insert · rest_pin · round_open · tier 위에서)"
ok "BEFORE INSERT 트리거 이름 순서 — …round_open < …seeable < …tier" "trg_taam_guard_ticket_hidden_round,trg_taam_guard_ticket_insert,trg_taam_guard_ticket_rest_pin,trg_taam_guard_ticket_round_open,trg_taam_guard_ticket_seeable,trg_taam_guard_ticket_tier" \
  "$(q "select string_agg(tgname, ',' order by tgname collate \"C\") from pg_trigger where tgrelid='public.tickets'::regclass and not tgisinternal and (tgtype & 2) <> 0 and (tgtype & 4) <> 0")"
ok "[수정1 R2] 가드는 INSERT 와 UPDATE OF status 에 걸린다(DELETE 아님 · 다른 칸 UPDATE 아님) · 켜져 있다" "t/O" "$(q "select ((tgtype & 4) <> 0 and (tgtype & 16) <> 0 and (tgtype & 8) = 0 and tgattr::text = (select attnum::text from pg_attribute where attrelid = 'public.tickets'::regclass and attname = 'status'))::text::char(1) || '/' || tgenabled::text from pg_trigger where tgname = 'trg_taam_guard_ticket_seeable'")"
ok "제한 없는 회원 T·M · 일반 회차 → 홀드" "hold/hold" "$(hold $T R_all)/$(hold $M R_all)"
O=$(ses $BAN rollback "insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price) values ('$BAN','$RA','R_all','2027.03.01','hold','PAYH-ban-1', 0)")
ok "이용 제한 회원 · 일반 회차 → SQLSTATE P0001 · 메시지는 정확히 TICKET_NOT_AVAILABLE" "P0001|TICKET_NOT_AVAILABLE" "$(st "$O")|$(msg "$O")"
ok "  그 오류에 DETAIL · HINT 가 없다(이유를 안 알린다)" 0 "$(echo "$O" | grep -c -E '^(DETAIL|HINT):')"
ok "기한 지난 제한 → 홀드 / 오늘까지인 제한 → 거절" "hold/P0001:TICKET_NOT_AVAILABLE" "$(hold $BEX R_all)/$(hold $BT R_all)"
ok "차단 명단의 T → 거절 / 명단 밖 M → 홀드" "P0001:TICKET_NOT_AVAILABLE/hold" "$(hold $T R_block)/$(hold $M R_block)"
ok "전용 명단: 명단의 T → 홀드 / 명단 밖 M → 거절" "hold/P0001:TICKET_NOT_AVAILABLE" "$(hold $T R_allow)/$(hold $M R_allow)"
ok "전용+차단 둘 다 걸린 T → 거절" "P0001:TICKET_NOT_AVAILABLE" "$(hold $T R_both)"
ok "공개 대상 등급 [M]: M 홀드 / T 거절 / 만료된 M 거절" "hold/P0001:TICKET_NOT_AVAILABLE/P0001:TICKET_NOT_AVAILABLE" "$(hold $M R_cM)/$(hold $T R_cM)/$(hold $MX R_cM)"
ok "공개 대상 방문 [재방문·단골]: 단골 REG 홀드 / 방문 기록 없는 T 거절" "hold/P0001:TICKET_NOT_AVAILABLE" "$(hold $REG R_cV)/$(hold $T R_cV)"
ok "깨진 audience 회차도 그대로 산다" "hold/hold" "$(hold $T R_bad_str)/$(hold $T R_bad_tiers)"
echo "── D-1. 등급 축은 그대로(등급 가드가 답한다 — 숨김 가드가 가로채지 않는다)"
ok "T 가 M 전용 회차 → TIER_BLOCKED(42501 · 종전 문구)" "42501:TIER_BLOCKED" "$(hold $T R_M)"
ok "게스트 A 가 회원 전용(빈 값) 회차 → GUEST_BLOCKED(종전)" "42501:GUEST_BLOCKED" "$(hold $A R_all)"
ok "게스트 A 가 게스트석 열린 T 회차 → 확정 대기(pending_confirm · 게스트석 규칙 그대로)" "pending_confirm" "$(hold $A R_Tg)"
ok "숨김이 등급보다 먼저 답한다: 제한된 T 가 M 전용 회차 → TICKET_NOT_AVAILABLE(등급 문구가 아니다)" "P0001:TICKET_NOT_AVAILABLE" "$(val "$(ses $BAN rollback "insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$BAN','$RA','R_M','hold','PAYH-bm', 0)")")"
echo "── D-2. 서버 경로(Edge 카드 확정 폴백 · service_role) — 행 주인으로 판정"
ok "제한 회원의 PAYC- 폴백 INSERT → 거절(→ Edge seat_lost: 예치금 환원·카드 취소)" "P0001:TICKET_NOT_AVAILABLE" "$(srv $BAN R_all PAYC-R_all_1)"
ok "제한 회원의 만료 홀드 id 재사용(PAYH-) 폴백 → 거절" "P0001:TICKET_NOT_AVAILABLE" "$(srv $BAN R_all PAYH-R_all-old)"
ok "차단 명단 T 의 폴백 → 거절 / 일반 회원 M 의 폴백 → 들어간다" "P0001:TICKET_NOT_AVAILABLE/active" "$(srv $T R_block PAYC-b1)/$(srv $M R_block PAYC-b2)"
ok "운영 행은 제한 회원이어도 통과: INV- · INVH-(hold) · LINK- · MAN-(manual) · KSK-" "active/hold/active/manual/active" "$(srv $BAN R_all INV-aaaa-1)/$(srv $BAN R_all INVH-1 hold)/$(srv $BAN R_all LINK-x1)/$(srv $BAN R_all MAN-1 manual)/$(srv $BAN R_all KSK-1)"
# 🆕 수정 1차 R1 — toss-confirm/billing-charge 의 convertHoldToActive 는 회원이 toss-order 에 보낸 홀드 id 를 그대로 purchase_id 로 쓴다(service_role INSERT).
#   extra_data.order_id 가 그 회원의 티켓 카드 주문(payment_orders · ticket_topup)이면 purchase_id 가 무엇이든 회원 구매로 본다.
ORD="insert into public.payment_orders(order_id, user_id, purpose, amount, status) values ('taamord_ban','$BAN','ticket_topup',1000,'paid'), ('taamord_t','$T','ticket_topup',1000,'paid'), ('taamord_m','$M','ticket_topup',1000,'paid'), ('taamord_dep','$BAN','deposit_charge',1000,'paid');"
srvo(){ # srvo <주인> <회차> <구매 id> <주문 id> — 카드 확정 폴백 INSERT 와 같은 모양(extra_data: order_id · paidBy …)
  val "$(ses service rollback "$ORD insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, extra_data) values ('$1','$RA','$2', null,'active','$3', 1000, jsonb_build_object('seatHold', false, 'cardPaid', 1000, 'depositUsed', 0, 'buyerRole', 'user', 'paidBy', 'card+deposit', 'order_id', '$4')) returning status")"; }
ok "[수정1 R1] 카드 폴백 — 제한 회원 · 홀드 id 를 INV- 로 바꿔 보냄 → 거절" "P0001:TICKET_NOT_AVAILABLE" "$(srvo $BAN R_all INV-zz9k1 taamord_ban)"
ok "[수정1 R1] 카드 폴백 — 차단 T · KSK- / 전용 밖 M · 접두어 없음 / 소문자 pay → 거절" "P0001:TICKET_NOT_AVAILABLE/P0001:TICKET_NOT_AVAILABLE/P0001:TICKET_NOT_AVAILABLE" "$(srvo $T R_block KSK-1 taamord_t)/$(srvo $M R_allow zz1 taamord_m)/$(srvo $M R_allow pay-lower taamord_m)"
ok "[수정1 R1] 카드 폴백 — 숨김이 없는 회차·회원은 그대로 들어간다(INV- 모양이어도)" "active/active" "$(srvo $M R_all INV-zz9k2 taamord_m)/$(srvo $T R_allow LINK-zz taamord_t)"
ok "[수정1 R1] 주문이 그 회원 것이 아니거나 티켓 주문이 아니면 운영 행 그대로(종전)" "active/active" "$(srvo $BAN R_all INV-zz9k3 taamord_m)/$(srvo $BAN R_all INV-zz9k4 taamord_dep)"
ok "[수정1 R1] 로그인 세션(슈퍼어드민)이 넣는 운영 행은 주문 id 가 있어도 운영 행(관리자의 명시적 예외)" "active" "$(val "$(ses $SU rollback "$ORD insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price, extra_data) values ('$BAN','$RA','R_all','active','INV-su-1', 0, '{\"order_id\":\"taamord_ban\"}'::jsonb) returning status")")"
ok "[수정1 R1] 주문 표를 못 읽으면(이름이 바뀜) 통과 + 경고(구매 전체를 세우지 않는다)" "active/1" "$(O=$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $ORD alter table public.payment_orders rename to payment_orders_x; set local role service_role; set local request.jwt.claims = '{\"role\":\"service_role\"}'; insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price, extra_data) values ('$BAN','$RA','R_all','active','INV-noord', 0, '{\"order_id\":\"taamord_ban\"}'::jsonb) returning status; rollback;" 2>&1); echo "$(val "$O")/$(echo "$O" | grep -c 'WARNING:.*주문 확인 실패')")"
ok "접두어 없는 옛 행 · 취소·만료 상태의 PAY 행은 보지 않는다" "active/cancelled/expired" "$(srv $BAN R_all OLD-1)/$(srv $BAN R_all PAYC-c1 cancelled)/$(srv $BAN R_all PAYC-c2 expired)"
ok "없는 회차의 서버 PAYC- → 이 가드는 안 막는다(종전과 같다) / 회원 세션은 rest_pin 의 TICKET_NOT_FOUND 가 먼저" "active/42501:TICKET_NOT_FOUND" "$(srv $BAN NOPE PAYC-nope)/$(hold $BAN NOPE)"
ok "회차가 빈 PAY 행(서버) → 보지 않는다" "active" "$(val "$(ses service rollback "insert into public.tickets(user_id, restaurant_id, status, purchase_id, price) values ('$BAN','$RA','active','PAYC-notp', 0) returning status")")"
ok "슈퍼어드민 세션이 회원 이름으로 넣는 PAY 행도 주인으로 판정: 제한 회원 → 거절 · 일반 회원 → 들어간다" "P0001:TICKET_NOT_AVAILABLE/hold" "$(hold $SU R_all $BAN)/$(hold $SU R_all $M)"
ok "SQL Editor(postgres)가 넣는 PAY 행도 같다" "P0001:TICKET_NOT_AVAILABLE" "$(val "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$BAN','$RA','R_all','active','PAYC-sql', 0); rollback;" 2>&1)")"
echo "── D-3. 남의 uid 로 묻는 길이 없다 · 관리자 · 이미 가진 좌석"
ok "회원 T 가 남의 uid 로 홀드 → 제한 회원이든 아니든 같은 소유권 오류(42501)" "42501:/42501:" "$(hold $T R_all $BAN)/$(hold $T R_all $M)"
ok "  두 오류 글이 한 글자도 다르지 않다" "$(msg "$(ses $T rollback "insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$M','$RA','R_all','hold','PAYH-o', 0)")")" "$(msg "$(ses $T rollback "insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$BAN','$RA','R_all','hold','PAYH-o', 0)")")"
ok "주인이 슈퍼어드민: 전용 명단 밖 · 조건 회차 → 홀드" "hold/hold" "$(hold $SU R_allow)/$(hold $SU R_cV)"
ok "제한된 승인 파트너: 자기 매장 회차 홀드 / 남의 매장 회차 거절" "hold/P0001:TICKET_NOT_AVAILABLE" "$(hold $PB R_all)/$(hold $PB R_B $PB $RB)"
ok "승인 파트너: 자기 매장 회차의 차단 줄은 안 닿는다(홀드) / 남의 매장 회차의 차단 줄은 닿는다" "hold/P0001:TICKET_NOT_AVAILABLE" "$(hold $PT R_all)/$(hold $PT R_B $PT $RB)"
# 🆕 수정 1차 R2 — 홀드의 created_at 은 회원이 쓴다(미래 시각 · 1분마다 새로) → 5분 정리가 안 푼다. 확정 순간 다시 본다.
hconf(){ # hconf "<홀드 뒤 · 확정 전에 할 SQL>" <세션: service|postgres|uid> [새 상태=active] [created_at 식=now()] [홀드 주인=M] [회차=R_all] [구매 id] — 홀드를 넣고(서버) 확정 UPDATE
  local own=${5:-$M} tid=${6:-R_all} pid=${7:-PAYH-keep} pre=""
  case "$2" in service) pre="set local role service_role; set local request.jwt.claims = '{\"role\":\"service_role\"}';";; postgres) pre="";; *) pre="set local role authenticated; set local taam.uid = '$2';";; esac
  val "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price, created_at) values ('$own','$RA','$tid','hold','$pid', 0, ${4:-now()}); $1 $pre update public.tickets set status = '${3:-active}' where purchase_id = '$pid' returning status; rollback;" 2>&1)"; }
ok "[수정1 R2] 홀드를 잡은 뒤 제한 → 서버 확정(hold→active · service_role) 거절" "P0001:TICKET_NOT_AVAILABLE" "$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x');" service)"
ok "[수정1 R2] 미래 시각 홀드(2099 · 5분 정리가 못 푼다) → 며칠 뒤 차단 → 확정 거절 / 전용 명단이 생긴 뒤도 거절" "P0001:TICKET_NOT_AVAILABLE/P0001:TICKET_NOT_AVAILABLE" "$(hconf "insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_all','$M','block');" postgres active "'2099-01-01'::timestamptz")/$(hconf "insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_all','$T','allow');" service)"
ok "[수정1 R2] 회원 세션의 확정(예치금 확정 RPC 안 · pending_confirm 도) → 거절" "P0001:TICKET_NOT_AVAILABLE/P0001:TICKET_NOT_AVAILABLE" "$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x');" $M active)/$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x');" service pending_confirm)"
ok "[수정1 R2] 제한 없는 홀드의 확정 · 제한 뒤 홀드 반납(cancelled · expired · failed)은 통과" "active/cancelled/expired/failed" "$(hconf "" service)/$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x');" service cancelled)/$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x');" service expired)/$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x');" service failed)"
ok "[수정1 R2] 운영 홀드(INVH-)의 확정 · 소문자 payh- 홀드 확정(서버가 넣은 것)" "active/P0001:TICKET_NOT_AVAILABLE" "$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x');" service active "now()" $M R_all INVH-keep)/$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x');" service active "now()" $M R_all payh-keep)"
ok "[수정5 SRV-1] 패키지 카드 확정(서버 · taam.pkg_confirm)도 본다(종전 건너뜀) · 회원 세션의 패키지 예치금 확정도 본다" "P0001:TICKET_NOT_AVAILABLE/P0001:TICKET_NOT_AVAILABLE" "$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x'); set local taam.pkg_confirm = 'G1';" service)/$(hconf "insert into public.member_bans(user_id, reason) values ('$M','x'); set local taam.pkg_confirm = 'G1';" $M)"
ok "[수정1 R2] 확정된 좌석의 다른 상태 변경(active → used)은 그대로" "used" "$(val "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$M','$RA','R_all','active','PAYH-keep4', 0); insert into public.member_bans(user_id, reason) values ('$M','x'); update public.tickets set status = 'used' where purchase_id = 'PAYH-keep4' returning status; rollback;" 2>&1)")"
ok "확정된 좌석을 가진 뒤 제한 → 회원 본인 취소(UPDATE) 통과" "cancelled" "$(psql $H -U postgres -d $DB -At -c "begin; insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$M','$RA','R_all','active','PAYH-keep2', 0); insert into public.member_bans(user_id, reason) values ('$M','x'); set local taam.uid = '$M'; set local role authenticated; update public.tickets set status = 'cancelled' where purchase_id = 'PAYH-keep2' returning status; rollback;" 2>&1 | tail -1)"
ok "그 회차가 나중에 숨겨져도 방문 표시(UPDATE)는 통과" "attended" "$(psql $H -U postgres -d $DB -At -c "begin; insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$M','$RA','R_all','active','PAYH-keep3', 0); insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_all','$M','block'); update public.tickets set visit_status = 'attended' where purchase_id = 'PAYH-keep3' returning visit_status; rollback;" 2>&1 | tail -1)"
ok "패키지 홀드: 숨겨지지 않은 회차 P1a 는 잡히고 숨겨진 형제 P1b 는 거절 — 결제 전에 패키지 구매가 멈춘다" "hold/P0001:TICKET_NOT_AVAILABLE" "$(hold $T P1a)/$(hold $T P1b)"
echo "── D-4. 실패 방향"
BRK="create or replace function public._taam_ticket_rule(p_ticket_id text, p_user uuid, p_with_tier boolean) returns boolean language plpgsql stable security definer set search_path = public as \$f\$ begin raise exception 'boom'; end \$f\$;"
brk(){ # brk "<고장 내는 SQL>" <세션 uid> <회차> — 고장 낸 트랜잭션 안에서 회원 홀드(되돌린다)
  psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $1 set local taam.uid = '$2'; set local role authenticated; insert into public.tickets(user_id, restaurant_id, ticket_product_id, status, purchase_id, price) values ('$2','$RA','$3','hold','PAYH-brk', 0) returning status; rollback;" 2>&1; }
ok "규칙 함수가 고장: 숨길 까닭이 없는 회원·회차는 그대로 산다(규칙을 부르지도 않는다)" "hold" "$(val "$(brk "$BRK" $M R_all)")"
ok "규칙 함수가 고장: 이용 제한 회원은 막힌다" "P0001:TICKET_NOT_AVAILABLE" "$(val "$(brk "$BRK" $BAN R_all)")"
ok "규칙 함수가 고장: 전용 명단이 걸린 회차는 명단의 회원도 막힌다(막는 쪽)" "P0001:TICKET_NOT_AVAILABLE" "$(val "$(brk "$BRK" $T R_allow)")"
ok "규칙 함수가 고장: 기한 지난 제한 줄이 남은 회원도 막힌다(막는 쪽 — 줄을 지우면 풀린다)" "P0001:TICKET_NOT_AVAILABLE" "$(val "$(brk "$BRK" $BEX R_all)")"
O=$(brk "alter table public.member_bans rename to member_bans_x;" $M R_all)
ok "앞 검사가 고장(표 이름이 바뀜): 구매는 통과 + 경고" "hold/1" "$(val "$O")/$(echo "$O" | grep -c 'WARNING:.*구매 가드 앞 검사 실패')"
ok "앞 검사가 고장: 제한 회원도 통과한다(여는 쪽 — 구매 전체를 세우지 않는다)" "hold" "$(val "$(brk "alter table public.member_bans rename to member_bans_x;" $BAN R_all)")"
ok "가드를 지우면(되돌리기) 제한 회원이 다시 홀드를 잡는다 — 막는 것은 이 트리거 하나다" "hold" "$(val "$(brk "drop trigger trg_taam_guard_ticket_seeable on public.tickets;" $BAN R_all)")"

echo "── D-5. [수정2 S1] 패키지 카드 — 제한 전에 잡은 홀드도 묶음 등록 · 카드 주문에서 막힌다(라이브 패키지 함수 · tickets 가드 위)"
#   따로 만든 DB(${DB}_pkg): 기본 픽스처 + 이 마이그레이션 + pkg/(라이브 원문 — 패키지 등록·주문·확정 · tickets 가드 · 연결)
DBP=${DB}_pkg
build $DBP
# 🆕 수정 6차 L2 — 새 DB 에 처음 설치할 때(대기 명단 표를 새로 만든다) 이 파일이 auth.users 를 잠그지 않는다(로그인·OTP·가입이 안 기다린다).
#   같은 트랜잭션 끝에서 이 백엔드가 auth.users 에 잡은 잠금(AccessShare 말고)을 센다 — 수정 5차 판(FK)은 ShareRowExclusive 1
psql $H -U postgres -d $DBP -v ON_ERROR_STOP=1 --single-transaction -f $MIG \
  -c "select 'AUTHLOCK=' || count(*) from pg_locks where pid = pg_backend_pid() and locktype = 'relation' and relation = 'auth.users'::regclass and mode <> 'AccessShareLock'" > $OUT/pkg_mig.txt 2>&1 || { echo "❌ D-5 마이그레이션 실패"; FAIL=$((FAIL+1)); }
ok "[수정6 L2] 처음 설치(대기 명단 표를 새로 만듦) — auth.users 에 쓰기를 막는 잠금 0 · 대기 명단 표에 auth.users FK 0" "AUTHLOCK=0/0" \
  "$(grep -o 'AUTHLOCK=[0-9]*' $OUT/pkg_mig.txt)/$(psql $H -U postgres -d $DBP -At -c "select count(*) from pg_constraint where conrelid = 'public.ticket_access_staged'::regclass and contype = 'f'")"
for f in $FX/pkg/*.sql; do { echo "set check_function_bodies = off;"; cat "$f"; } | psql $H -U postgres -d $DBP -v ON_ERROR_STOP=1 >/dev/null || { echo "❌ D-5 픽스처 실패 $f"; FAIL=$((FAIL+1)); }; done
PP_="psql $H -U postgres -d $DBP -At"
sp(){ # sp <service|uid> "<sql>" — 앱/Edge 세션(커밋)
  local pre; case "$1" in service) pre="set local role service_role; set local request.jwt.claims = '{\"role\":\"service_role\"}';";; *) pre="set local role authenticated; set local taam.uid = '$1';";; esac
  val "$(psql $H -U taam_t_authn -d $DBP -At -v VERBOSITY=verbose -c "begin; $pre $2; commit;" 2>&1)"; }
pkh(){ # pkh <회원> <접미> — 그 회원이 패키지 PKG(G_pk · G_pk2) 홀드 둘(앱 문장 · created_at 을 먼 미래로 함께 보냄)
  sp $1 "insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, party_size, extra_data, created_at) values ('$1','$RB','G_pk','2027.05.03','hold','PAYH-pk$2-a',0,2,'{\"pkg\":\"PKG\"}','2099-01-01'), ('$1','$RB','G_pk2','2027.05.04','hold','PAYH-pk$2-b',0,2,'{\"pkg\":\"PKG\"}','2099-01-01') returning 'ok'"; }
pks(){ sp $1 "select (public.taam_package_start('PKG', 2, array['PAYH-pk$2-a','PAYH-pk$2-b'], 4000000))->>'group_id'"; }
ok "픽스처: 패키지 함수 8개 = 라이브 md5" "8" "$($PP_ -c "select count(*) from pg_proc where pronamespace='public'::regnamespace and md5(prosrc) in ('9724918c2178943a9773cbbdb2953413','b2653a875fb4fb8ea8d8fdc4adc017eb','7d748fdae01279799834be5139fb50d6','9d6710283a643ddc431fa402baf6aff9','e939b5c286a4d571e8a488825aed8b53','8c886ab65ca41a645ccf27c2cb6c4ff8','19a792bf98acf1efaf32de2a6edb8739','2cbedfde93f0ec048e26460b771992ac')")"
# 대조 — 제한 없는 G1: 홀드 → 묶음 → 카드 주문 → 승인(paid) → 카드 확정 = 두 좌석 확정(입구 가드가 정상 흐름을 막지 않는다)
pkh $G1 1 >/dev/null; GG1=$(pks $G1 1)
O1=$(sp service "select public.taam_package_order_prepare('$GG1', '$G1')->>'order_id'")
$PP_ -c "update public.payment_orders set status = 'paid', payment_key = 'pk_t1' where order_id = '$O1'" >/dev/null 2>&1
ok "대조: 제한 없는 회원 — 묶음 등록 · 카드 주문 · 카드 확정이 그대로 돈다(좌석 둘 확정)" "taampkg/t/active,active" "$(echo "$O1" | cut -c1-7)/$(sp service "select (public.taam_package_confirm_card('$O1'))->>'ok'" | cut -c1)/$($PP_ -c "select string_agg(status, ',' order by purchase_id) from public.tickets where purchase_id like 'PAYH-pk1-%'")"
# 🆕 수정 5차 SRV-1 — 카드 주문(결제창)을 만든 「뒤」 제한 → 승인(paid) → 카드 확정(service_role · taam.pkg_confirm)이 거절된다(종전엔 좌석 둘이 확정됐다).
#   Edge 는 이 거절을 분명한 거절('unavailable')로 읽어 주문을 닫고 카드를 전액 취소한다(수정 4차). 묶음·좌석·원장은 그대로(통째로 롤백).
pkh $G4 5 >/dev/null; GG4=$(pks $G4 5)
O4=$(sp service "select public.taam_package_order_prepare('$GG4', '$G4')->>'order_id'")
$PP_ -c "select public.taam_member_ban_set('$G4', 'SRV-1 시험', null)" >/dev/null
$PP_ -c "update public.payment_orders set status = 'paid', payment_key = 'pk_t4' where order_id = '$O4'" >/dev/null 2>&1
ok "[수정5 SRV-1] 카드 주문 뒤 제한 · 승인 → 카드 확정 거절(P0001 TICKET_NOT_AVAILABLE) · 좌석 홀드 그대로 · 묶음 hold · 원장 0줄 · 새 카드 주문도 거절" "taampkg/P0001:TICKET_NOT_AVAILABLE/hold,hold/hold/0/P0001:TICKET_NOT_AVAILABLE" \
  "$(echo "$O4" | cut -c1-7)/$(sp service "select (public.taam_package_confirm_card('$O4'))::text")/$($PP_ -c "select string_agg(status, ',' order by purchase_id) from public.tickets where purchase_id like 'PAYH-pk5-%'")/$($PP_ -c "select status from public.ticket_package_orders where id = '$GG4'")/$($PP_ -c "select count(*) from public.deposit_transactions where user_id = '$G4'")/$(sp service "select public.taam_package_order_prepare('$GG4', '$G4')::text")"
ok "[수정5 SRV-1]   제한을 풀면 같은 주문의 카드 확정이 된다(가드는 지금의 제한만 본다)" "t/active,active" \
  "$($PP_ -c "select public.taam_member_ban_clear('$G4')" >/dev/null; sp service "select (public.taam_package_confirm_card('$O4'))->>'ok'" | cut -c1)/$($PP_ -c "select string_agg(status, ',' order by purchase_id) from public.tickets where purchase_id like 'PAYH-pk5-%'")"
# S1 — 제한 전에 홀드만 잡아 두고(먼 미래 시각 · 5분 정리가 못 푼다), 제한 뒤 묶음 등록
pkh $G3 3 >/dev/null
$PP_ -c "select public.taam_member_ban_set('$G3', 'S1 시험', null)" >/dev/null
ok "[수정2 S1] 제한 뒤 새 패키지 홀드는 거절(종전) · 홀드 정리는 못 푼다(먼 미래 시각)" "P0001:TICKET_NOT_AVAILABLE/hold,hold" "$(sp $G3 "insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, party_size, extra_data) values ('$G3','$RB','G_pk','2027.05.03','hold','PAYH-pk3-c',0,2,'{\"pkg\":\"PKG\"}') returning 1")/$($PP_ -c "select string_agg(status, ',' order by purchase_id) from public.tickets where purchase_id in ('PAYH-pk3-a','PAYH-pk3-b')")"
ok "[수정2 S1] 제한 전 홀드로 묶음 등록(taam_package_start · 회원 세션) → 거절 · 묶음 줄이 안 생긴다" "P0001:TICKET_NOT_AVAILABLE/0" "$(pks $G3 3)/$($PP_ -c "select count(*) from public.ticket_package_orders where user_id = '$G3'")"
# 묶음을 먼저 만든 뒤 제한 → 카드 주문(Edge order · service_role)
pkh $G2 2 >/dev/null; GG2=$(pks $G2 2)
ok "  (G2 의 묶음은 제한 전에 만들어졌다)" "PKO" "$(echo "$GG2" | cut -c1-3)"
$PP_ -c "insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('G_pk2', '$G2', 'block')" >/dev/null
ok "[수정2 S1] 묶음 뒤 한 회차 차단 → 카드 주문(taam_package_order_prepare · service_role) 거절 · 주문 줄이 안 생긴다 · 좌석은 홀드 그대로(확정 안 됨)" "P0001:TICKET_NOT_AVAILABLE/0/hold,hold" "$(sp service "select public.taam_package_order_prepare('$GG2', '$G2')::text")/$($PP_ -c "select count(*) from public.payment_orders where metadata->>'group_id' = '$GG2'")/$($PP_ -c "select string_agg(status, ',' order by purchase_id) from public.tickets where purchase_id like 'PAYH-pk2-%'")"
ok "[수정2 S1] 같은 묶음의 예치금 확정(회원 세션)도 거절(가드 UPDATE 갈래 · 종전)" "P0001:TICKET_NOT_AVAILABLE" "$($PP_ -c "update public.profiles set general_deposit_balance = 5000000 where id = '$G2'" >/dev/null; sp $G2 "select public.taam_package_confirm_deposit('$GG2', 4000000)::text")"
ok "[수정2 S1] 카드 주문 줄을 직접 넣어도(package_topup · 숨긴 묶음) 거절 · 다른 용도(ticket_topup)는 그대로" "P0001:TICKET_NOT_AVAILABLE/ok" "$(sp service "insert into public.payment_orders(order_id, user_id, purpose, amount, status, metadata) values ('taampkg_x', '$G2', 'package_topup', 1000, 'pending', jsonb_build_object('group_id', '$GG2')) returning 'ok'")/$(sp service "insert into public.payment_orders(order_id, user_id, purpose, amount, status, metadata) values ('taamord_x', '$G2', 'ticket_topup', 1000, 'pending', '{}') returning 'ok'")"
ok "[수정2 S1] 묶음 줄이 없어도 주문 메타의 구매 id 로 판정한다" "P0001:TICKET_NOT_AVAILABLE" "$(sp service "insert into public.payment_orders(order_id, user_id, purpose, amount, status, metadata) values ('taampkg_y', '$G2', 'package_topup', 1000, 'pending', jsonb_build_object('group_id', 'PKO-none', 'purchase_ids', jsonb_build_array('PAYH-pk2-a','PAYH-pk2-b'))) returning 'ok'")"
ok "[수정2 S1] 관리자(그 매장 승인 파트너)의 패키지 묶음 — 이용 제한이 걸려도 자기 매장 회차라 통과(규칙 단계 ②)" "PKO" "$($PP_ -c "insert into public.admin_grants(user_id, rest_id, status) values ('$GX','$RB','approved')" >/dev/null; pkh $GX 4 >/dev/null; $PP_ -c "select public.taam_member_ban_set('$GX', 'S1 파트너', null)" >/dev/null; pks $GX 4 | cut -c1-3)"
ok "[수정2 S1] 앞 검사가 고장(표 이름이 바뀜) → 묶음 등록은 통과 + 경고(여는 쪽)" "1" "$(psql $H -U postgres -d $DBP -At -v VERBOSITY=verbose -c "begin; alter table public.member_bans rename to member_bans_x; select public._taam_th_rounds_blocked(array['G_pk'], '$G3'); rollback;" 2>&1 | grep -c 'WARNING:.*패키지 가드 앞 검사 실패')"
ok "[수정2 S1] 규칙이 고장 → 까닭이 있는 회원은 막는다(닫는 쪽)" "t" "$(psql $H -U postgres -d $DBP -At -c "begin; create or replace function public._taam_ticket_rule(p_ticket_id text, p_user uuid, p_with_tier boolean) returns boolean language plpgsql stable security definer set search_path = public as \$f\$ begin raise exception 'boom'; end \$f\$; select public._taam_th_rounds_blocked(array['G_pk'], '$G3'); rollback;" 2>&1 | grep -E '^(t|f)$')"
ok "[수정2 S1] 도우미·트리거 함수는 로그인·비로그인이 직접 못 부른다" "42501/42501" "$(st "$(psql $H -U taam_t_authn -d $DBP -At -v VERBOSITY=verbose -c "begin; set local role authenticated; set local taam.uid = '$G1'; select public._taam_th_rounds_blocked(array['G_pk'], '$G3'); rollback;" 2>&1)")/$(st "$(psql $H -U taam_t_authn -d $DBP -At -v VERBOSITY=verbose -c "begin; set local role anon; select public._taam_th_group_rounds(array['x'], 'PKG'); rollback;" 2>&1)")"

echo "── E. 회원 RPC taam_my_hidden_tickets()"
NONE='{"v": 1, "all": false, "ids": []}'
ok "비로그인 → 없음" "$NONE" "$(mine anon)"
ok "슈퍼어드민 → 없음" "$NONE" "$(mine $SU)"
ok "이용 제한 회원 → all" '{"v": 1, "all": true, "ids": []}' "$(mine $BAN)"
ok "기한이 오늘까지인 제한 → all / 어제까지 → all 아님" "true/false" "$(rpc $BT rollback "public.taam_my_hidden_tickets()" "r->>'all'")/$(rpc $BEX rollback "public.taam_my_hidden_tickets()" "r->>'all'")"
exp(){ q "select coalesce(jsonb_agg(x order by x), '[]'::jsonb)::text from unnest(array[$1]::text[]) x"; }
ids(){ rpc "$1" rollback "public.taam_my_hidden_tickets()" "(r->'ids')::text"; }
ok "회원 T: 차단 4(지난 회차 포함) · 패키지 형제 P1a · 조건 7 — M 전용(R_M)·풀린 패키지 형제(P2a)·전용 명단 안(R_allow)은 없음" \
  "$(exp "'R_block','R_both','R_past','P1b','P2b','P1a','R_cM','R_cMV','R_bad_mix','R_cV','R_Cv','R_norest','R_upl'")" "$(ids $T)"
ok "회원 M: 전용 명단 밖 · 등급 [T] · 방문 조건 · 깨진 등급 조건(R_bad_mix — 아무도 못 맞춤)" "$(exp "'R_allow','R_cT','R_cV','R_Cv','R_norest','R_upl','R_bad_mix'")" "$(ids $M)"
ok "게스트 A: 전용 명단 둘 · 등급 조건 넷 · 방문 조건 넷 — 등급 미달 회차(R_T · R_M · R_Tg)는 없음" \
  "$(exp "'R_allow','R_both','R_cM','R_cT','R_cMV','R_bad_mix','R_cV','R_Cv','R_norest','R_upl'")" "$(ids $A)"
ok "단골 REG(T): 방문 조건이 반대로 걸린다(첫 방문 전용 회차가 숨김)" "$(exp "'R_allow','R_both','R_cM','R_cMV','R_bad_mix','R_cF','R_norest'")" "$(ids $REG)"
ok "제한된 승인 파트너: all 아님 · 자기 매장 밖 회차 전부 + 패키지 형제(P3a) — 자기 매장 회차는 없음" \
  "false|$(exp "'R_B','R_Cv','R_norest','P3b','P3a','G_r1','G_r2','G_pk','G_pk2'")" "$(rpc $PB rollback "public.taam_my_hidden_tickets()" "(r->>'all') || '|' || (r->'ids')::text")"
ok "승인 파트너(제한 없음): 자기 매장 회차는 조건·명단이 안 닿는다 — 남의 매장 것만" "$(exp "'R_B','R_Cv','R_norest'")" "$(ids $PT)"
DIFF=""
for u in $ALLU $NP $G1; do
  a=$(rpc $u rollback "public.taam_my_hidden_tickets()" "(r->>'all') || '|' || (r->'ids')::text")
  b=$(q "select case when (public.taam_is_banned('$u') and not exists (select 1 from public.admin_grants g where g.user_id = '$u' and g.status = 'approved') and not exists (select 1 from public.profiles p where p.id = '$u' and p.role = 'super_admin')) then 'true|[]' when exists (select 1 from public.profiles p where p.id = '$u' and p.role = 'super_admin') then 'false|[]' else 'false|' || (select coalesce(jsonb_agg(tp.id order by tp.id), '[]'::jsonb)::text from public.ticket_products tp where tp.status <> 'pending' and public._taam_ticket_hidden_for(tp.id, '$u')) end")
  [ "$a" = "$b" ] || DIFF="$DIFF $(q "select label from th_ref.names where uid = '$u'")"
done
ok "회원 19명(탈퇴·테스트·프로필 없음 포함): RPC 의 답 = 승인 대기가 아닌 전 회차에 _taam_ticket_hidden_for 를 돌린 답 (all ⇔ 활성 제한 + 승인 권한 없음)" "" "$DIFF"
PEND="insert into public.ticket_products(id, rest_id, rest_name, status, date, time, audience) values ('R_pendB','$RB','B','pending','2027.06.01','18:00', null), ('R_pendC','$RA','A','pending','2027.06.02','18:00', '{\"mode\":\"conditions\",\"tiers\":[\"M\"]}'), ('R_pendP','$RB','B','pending','2027.06.03','18:00', null); insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_pendB','$M','allow'), ('R_pendB','$T','block'); insert into public.ticket_package_rounds(ticket_product_id, package_id, sort) values ('R_pendP','PK3',2);"
pmine(){ psql $H -U postgres -d $DB -At -c "begin; $PEND set local role authenticated; set local taam.uid = '$1'; select (select string_agg(x, ',' order by x) from jsonb_array_elements_text(public.taam_my_hidden_tickets()->'ids') x where x like 'R_pend%'); rollback;" 2>&1 | tail -1; }
ok "[수정1 R5] 승인 대기 회차는 답에 안 실린다 — 제한된 승인 파트너(남의 매장 · 패키지 형제) · 차단 T · 전용 밖 A · 등급 조건 밖 T" "///" "$(pmine $PB)/$(pmine $T)/$(pmine $A)/$(pmine $REG)"
ok "[수정1 R5]   그 회원들은 그 회차를 못 읽는다(RLS 대역 taam_tp_visible) — 숨긴 답이 존재를 알리던 것" "f/f" "$(psql $H -U postgres -d $DB -At -c "begin; $PEND set local role authenticated; set local taam.uid = '$PB'; select public.taam_tp_visible('pending', '$RB')::text::char(1); rollback;" 2>&1 | tail -1)/$(psql $H -U postgres -d $DB -At -c "begin; $PEND set local role authenticated; set local taam.uid = '$T'; select public.taam_tp_visible('pending', '$RA')::text::char(1); rollback;" 2>&1 | tail -1)"
ok "읽기 전용 트랜잭션에서도 돈다(PostgREST 의 stable 함수 호출)" "$(ids $T)" "$(val "$($AP -c "begin read only; set local role authenticated; set local taam.uid = '$T'; select (public.taam_my_hidden_tickets()->'ids')::text; rollback;" 2>&1)")"
ok "답에 사유·누가·언제가 없다 — 키는 v · all · ids 뿐" "all,ids,v" "$(rpc $T rollback "public.taam_my_hidden_tickets()" "(select string_agg(k, ',' order by k) from jsonb_object_keys(r) k)")"
# 빠른 길 — 아무것도 안 걸린 상태에서 규칙 함수를 깨도 답이 나온다
CLEAN="delete from public.ticket_access_lists; delete from public.member_bans; update public.ticket_products set audience = null;"
BRK2="create or replace function public._taam_ticket_rule_why(p_ticket_id text, p_user uuid, p_with_tier boolean) returns text language plpgsql stable security definer set search_path = public as \$f\$ begin raise exception 'boom'; end \$f\$;"
fast(){ psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $1 set local taam.uid = '$2'; set local role authenticated; select public.taam_my_hidden_tickets()::text; rollback;" 2>&1; }
ok "빠른 길: 제한·명단·조건이 하나도 없으면 없음 — 규칙 함수가 깨져 있어도(= 부르지 않는다)" "$NONE" "$(val "$(fast "$CLEAN $BRK2" $T)")"
ok "빠른 길: 남의 차단 줄만 있을 때도 다른 회원은 빠른 길" "$NONE" "$(val "$(fast "$CLEAN insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_all','$T','block'); $BRK2" $M)")"
ok "빠른 길이 아닐 때 규칙이 깨져 있으면 답 대신 오류(앱은 직전 답을 쓴다 — 넓히지 않는다)" "P0001" "$(st "$(fast "$BRK2" $T)")"
ok "빠른 길이 아닌 까닭 넷 — 내 줄 · 전용 명단 하나 · 조건 회차 하나 · 내 제한(파트너)" "P0001/P0001/P0001/P0001" \
  "$(st "$(fast "$CLEAN insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_all','$T','block'); $BRK2" $T)")/$(st "$(fast "$CLEAN insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_all','$M','allow'); $BRK2" $T)")/$(st "$(fast "$CLEAN update public.ticket_products set audience = '{\"mode\":\"conditions\",\"tiers\":[\"M\"]}' where id = 'R_all'; $BRK2" $T)")/$(st "$(fast "$CLEAN insert into public.member_bans(user_id, reason) values ('$PT','x'); $BRK2" $PT)")"

echo "── F. 읽기·쓰기 권한 (D4 · D5)"
ok "회원은 자기 제한 줄을 못 읽는다(0줄) — 사유가 API 로 안 나간다" "0" "$(val "$(ses $BAN rollback "select count(*) from public.member_bans")")"
ok "회원은 자기 차단 줄을 못 읽는다(0줄) · 자기 전용 줄은 읽는다(네 칸)" "0/R_allow,R_both" "$(val "$(ses $T rollback "select count(*) from public.ticket_access_lists where access_type = 'block'")")/$(val "$(ses $T rollback "select string_agg(ticket_id, ',' order by ticket_id) from public.ticket_access_lists where user_id = '$T' and access_type = 'allow' and id is not null")")"
ok "회원은 남의 전용 줄을 못 읽는다(R_both 의 M 줄)" "0" "$(val "$(ses $T rollback "select count(*) from public.ticket_access_lists where user_id <> '$T'")")"
ok "회원: note · added_by · added_at · select * → 42501" "42501/42501/42501/42501" "$(st "$(ses $T rollback "select note from public.ticket_access_lists")")/$(st "$(ses $T rollback "select added_by from public.ticket_access_lists")")/$(st "$(ses $T rollback "select added_at from public.ticket_access_lists")")/$(st "$(ses $T rollback "select * from public.ticket_access_lists")")"
ok "비로그인: 세 표 전부 42501" "42501/42501/42501" "$(st "$(ses anon rollback "select ticket_id from public.ticket_access_lists")")/$(st "$(ses anon rollback "select user_id from public.member_bans")")/$(st "$(ses anon rollback "select id from public.ticket_hide_log")")"
ok "회원: 감사 표는 0줄(권한은 있고 정책이 거른다) — 슈퍼어드민은 읽는다" "0/t" "$(val "$(ses $T rollback "select count(*) from public.ticket_hide_log")")/$(val "$(ses $SU rollback "select (count(*) >= 0)::text::char(1) from public.ticket_hide_log")")"
for f in "_taam_ticket_rule_why('R_all', '$BAN', false)" "_taam_ticket_rule('R_all', '$BAN', false)" "_taam_ticket_hide_why('R_all', '$BAN')" "_taam_ticket_hidden_for('R_all', '$BAN')" "_taam_visit_tier_raw('$REG', '$RA')" "_taam_visit_count_raw('$REG', '$RA')" "taam_ticket_visible('R_all', '$BAN')" "taam_is_banned('$BAN')" "taam_can_manage_ticket_as('R_all', '$PT')" "_taam_th_member_json('$BAN')" "_taam_th_nudge('R_all')"; do
  ok "직접 실행 불가(회원·슈퍼어드민 세션·비로그인): ${f%%(*}" "42501/42501/42501" "$(st "$(ses $T rollback "select public.$f")")/$(st "$(ses $SU rollback "select public.$f")")/$(st "$(ses anon rollback "select public.$f")")"
done
ok "service_role 은 규칙 함수를 부를 수 있다" "ban" "$(val "$(ses service rollback "select public._taam_ticket_rule_why('R_all', '$BAN', false)")")"
ok "[수정1 R4] 비로그인: user_can_see_ticket · can_manage_ticket_access 실행 불가 — 회차마다 전용 명단 유무를 묻던 길" "42501/42501" "$(st "$(ses anon rollback "select public.user_can_see_ticket('R_allow')")")/$(st "$(ses anon rollback "select public.can_manage_ticket_access('R_allow')")")"
ok "[수정1 R4] 로그인 세션·service_role 은 그대로 부른다" "f/f/t" "$(val "$(ses $M rollback "select public.user_can_see_ticket('R_allow')::text::char(1)")")/$(val "$(ses $M rollback "select public.can_manage_ticket_access('R_allow')::text::char(1)")")/$(val "$(ses service rollback "select public.user_can_see_ticket('R_all')::text::char(1)")")"
ok "ticket_ids_with_allowlist: 비로그인 ✗ · 회원 ✓(옛 앱 폴백)" "42501/2" "$(st "$(ses anon rollback "select count(*) from public.ticket_ids_with_allowlist()")")/$(val "$(ses $T rollback "select count(*) from public.ticket_ids_with_allowlist()")")"
for who in $T $PT $SU; do
  L=$(q "select label from th_ref.names where uid = '$who'")
  ok "직접 쓰기 불가($L 세션) — 명단 INSERT · UPDATE · DELETE" "42501/42501/42501" "$(st "$(ses $who rollback "insert into public.ticket_access_lists(ticket_id, user_id, access_type, added_by) values ('R_all','$M','block','$SU')")")/$(st "$(ses $who rollback "update public.ticket_access_lists set access_type = 'allow' where ticket_id = 'R_block'")")/$(st "$(ses $who rollback "delete from public.ticket_access_lists where ticket_id = 'R_block'")")"
  ok "직접 쓰기 불가($L 세션) — 이용 제한 INSERT(옛 화면의 upsert) · UPDATE · DELETE" "42501/42501/42501" "$(st "$(ses $who rollback "insert into public.member_bans(user_id, reason, banned_by) values ('$M', null, null) on conflict (user_id) do update set reason = excluded.reason")")/$(st "$(ses $who rollback "update public.member_bans set until = null")")/$(st "$(ses $who rollback "delete from public.member_bans where user_id = '$BAN'")")"
done
ok "감사 표 직접 쓰기 불가(슈퍼어드민 세션)" "42501/42501" "$(st "$(ses $SU rollback "insert into public.ticket_hide_log(action) values ('ban_set')")")/$(st "$(ses $SU rollback "delete from public.ticket_hide_log")")"
ok "옛 앱의 조회 모양 — 회원: select ticket_id, user_id, access_type → 자기 전용 줄만" "2" "$(val "$(ses $T rollback "select count(*) from (select ticket_id, user_id, access_type from public.ticket_access_lists) s")")"
ok "옛 앱의 조회 모양 — 슈퍼어드민: select user_id, access_type (회차의 명단 전부)" "2" "$(val "$(ses $SU rollback "select count(*) from (select user_id, access_type from public.ticket_access_lists where ticket_id = 'R_both' and access_type = 'allow') s")")"
ok "옛 앱의 조회 모양 — 슈퍼어드민: select user_id, reason, banned_at, until from member_bans (4줄 전부)" "4" "$(val "$(ses $SU rollback "select count(*) from (select user_id, reason, banned_at, until from public.member_bans order by banned_at desc) s")")"
ok "승인 파트너는 이제 명단을 못 읽는다(자기 매장 회차 것도 · 자기 전용 줄이 없으니 0줄)" "0" "$(val "$(ses $PT rollback "select count(*) from (select ticket_id, user_id, access_type from public.ticket_access_lists) s")")"
ok "정의자 함수는 그대로 돈다 — 인원수(슈퍼어드민 · 파트너) · user_can_see_ticket" "t/t/f" "$(val "$(ses $SU rollback "select (public.taam_ticket_audience_count('R_block') > 0)::text::char(1)")")/$(val "$(ses $PT rollback "select (public.taam_ticket_audience_count('R_block') > 0)::text::char(1)")")/$(val "$(ses $M rollback "select public.user_can_see_ticket('R_allow')::text::char(1)")")"
ok "인원수는 파트너가 남의 매장 회차에 물으면 종전대로 거절" "42501" "$(st "$(ses $PT rollback "select public.taam_ticket_audience_count('R_B')")")"

echo "── G. 관리 RPC"
LOGN(){ q "select count(*) from public.ticket_hide_log"; }
LMX(){ q "select coalesce(max(id), 0) from public.ticket_hide_log"; }   # 수정 5차 — id 비교는 최대 id 로(되돌린 트랜잭션이 번호를 먹어 건수와 다르다)
for f in "taam_member_ban_set('$G1', '사유', null)" "taam_member_ban_clear('$G1')" "taam_member_bans_list()" "taam_ticket_access_set('G_r1', '$G1', 'block', null)" "taam_ticket_access_list('G_r1')" "taam_ticket_access_counts(null)" "taam_ticket_audience_stats('G_r1')" "taam_member_hidden_tickets('$G1')" "taam_ticket_hidden_uids(array['G_r1'])" "taam_ticket_hidden_check('G_r1', '$G1')"; do
  ok "권한: ${f%%(*} — 회원 FORBIDDEN · 승인 파트너 FORBIDDEN · 비로그인 실행 불가 · claim 없는 service_role 역할 FORBIDDEN" "42501:FORBIDDEN/42501:FORBIDDEN/42501:/42501:FORBIDDEN" \
    "$(code "$(ses $T rollback "select public.$f")")/$(code "$(ses $PT rollback "select public.$f")")/$(code "$(ses anon rollback "select public.$f")" | sed -E 's/:.*/:/')/$(code "$(ses svcnoclaim rollback "select public.$f")")"
done
ok "거절된 호출은 아무것도 안 남긴다(제한·명단·기록)" "4/12/0" "$(q "select count(*) from public.member_bans")/$(q "select count(*) from public.ticket_access_lists")/$(LOGN)"
echo "── G-1. 이용 제한"
ok "검사: 사유 빈 값·공백 REASON_REQUIRED · 201자 REASON_TOO_LONG · 어제 날짜 BAD_UNTIL · 없는 회원·null USER_NOT_FOUND · 슈퍼어드민 CANNOT_TARGET_ADMIN" \
  "P0001:REASON_REQUIRED/P0001:REASON_REQUIRED/P0001:REASON_TOO_LONG/P0001:BAD_UNTIL/P0001:USER_NOT_FOUND/P0001:USER_NOT_FOUND/P0001:CANNOT_TARGET_ADMIN" \
  "$(rpc $SU rollback "public.taam_member_ban_set('$G1', '', null)" "r")/$(rpc $SU rollback "public.taam_member_ban_set('$G1', '   ', null)" "r")/$(rpc $SU rollback "public.taam_member_ban_set('$G1', repeat('가', 201), null)" "r")/$(rpc $SU rollback "public.taam_member_ban_set('$G1', '사유', (now() at time zone 'Asia/Seoul')::date - 1)" "r")/$(rpc $SU rollback "public.taam_member_ban_set('$GH', '사유', null)" "r")/$(rpc $SU rollback "public.taam_member_ban_set(null, '사유', null)" "r")/$(rpc $SU rollback "public.taam_member_ban_set('$SU', '사유', null)" "r")"
ok "200자 사유 · 오늘 날짜 기한은 된다" "true/true" "$(rpc $SU rollback "public.taam_member_ban_set('$G1', repeat('가', 200), null)" "r->>'ok'")/$(rpc $SU rollback "public.taam_member_ban_set('$G1', '사유', (now() at time zone 'Asia/Seoul')::date)" "r->'ban'->>'active'")"
L0=$(LOGN)
ok "슈퍼어드민: G1 에 제한(기한 +30일 · 사유 앞뒤 공백은 잘라 적는다)" "true/true/노쇼 반복/true/$SU/[]" "$(rpc $SU commit "public.taam_member_ban_set('$G1', '  노쇼 반복  ', (now() at time zone 'Asia/Seoul')::date + 30)" "(r->>'ok') || '/' || (r->>'changed') || '/' || (r->'ban'->>'reason') || '/' || (r->'ban'->>'active') || '/' || (r->'ban'->>'banned_by') || '/' || (r->'warn')::text")"
ok "  표: 사유·기한·누가(호출자)·언제(방금)" "노쇼 반복|30|$SU|t" "$(q "select reason || '|' || (until - (now() at time zone 'Asia/Seoul')::date) || '|' || banned_by || '|' || (banned_at > now() - interval '1 minute')::text::char(1) from public.member_bans where user_id = '$G1'")"
ok "  기록 1줄: ban_set · 누가 = 슈퍼어드민 · 대상 · 사유" "1|ban_set|$SU|$G1|노쇼 반복" "$(q "select ($(LOGN) - $L0) || '|' || action || '|' || actor || '|' || user_id || '|' || (detail->>'reason') from public.ticket_hide_log order by id desc limit 1")"
ok "  그 회원은 이제 홀드를 못 잡는다 · 내 숨김 = all" "P0001:TICKET_NOT_AVAILABLE/true" "$(hold $G1 G_r1 $G1 $RB)/$(rpc $G1 rollback "public.taam_my_hidden_tickets()" "r->>'all'")"
L0=$(LOGN); BA=$(q "select banned_at from public.member_bans where user_id = '$G1'")
ok "같은 사유·기한으로 다시 → changed false · 쓰지 않음(banned_at 그대로) · 기록 없음" "false/t/0" "$(rpc $SU commit "public.taam_member_ban_set('$G1', '노쇼 반복', (now() at time zone 'Asia/Seoul')::date + 30)" "r->>'changed'")/$([ "$BA" = "$(q "select banned_at from public.member_bans where user_id = '$G1'")" ] && echo t)/$(( $(LOGN) - L0 ))"
ok "기한 없이 다시 걸면 옛 기한이 지워진다(무기한) — 기록 ban_update 1줄(옛·새 값)" "true//1|ban_update|30|" "$(rpc $SU commit "public.taam_member_ban_set('$G1', '노쇼 반복', null)" "(r->>'changed') || '/' || coalesce(r->'ban'->>'until', '')")/$(q "select ($(LOGN) - $L0) || '|' || action || '|' || ((detail->'old'->>'until')::date - (now() at time zone 'Asia/Seoul')::date) || '|' || coalesce(detail->'new'->>'until', '') from public.ticket_hide_log order by id desc limit 1")"
ok "서버(SQL Editor · postgres)가 걸면 누가 = null" "t" "$(q "select (r->'ban'->>'banned_by') is null from (select public.taam_member_ban_set('$G2', '서버 설정', null) as r) s")"
ok "service_role(claim)도 된다 · 승인 파트너에게 걸면 warn partner" "true/[\"partner\"]" "$(rpc service commit "public.taam_member_ban_set('$G3', 'Edge', null)" "r->>'ok'")/$(rpc $SU rollback "public.taam_member_ban_set('$PT', '파트너', null)" "(r->'warn')::text")"
ok "목록: today(한국 날짜) · 줄 수 7 · 최근 순(G3) · 활성 6(BAN·PB·BT 오늘까지·G1·G2·G3) · 설정자 이름(G1 = 슈퍼어드민) · 키" "t/7/이름-G3/6/1/t" "$(rpc $SU rollback "public.taam_member_bans_list()" "(r->>'today' = to_char((now() at time zone 'Asia/Seoul')::date, 'YYYY-MM-DD'))::text::char(1) || '/' || jsonb_array_length(r->'rows') || '/' || (r->'rows'->0->>'display_name') || '/' || (select count(*) from jsonb_array_elements(r->'rows') e where (e->>'active')::boolean) || '/' || (select count(*) from jsonb_array_elements(r->'rows') e where e->>'banned_by_name' = '이름-SU' and e->>'user_id' = '$G1') || '/' || (r->'rows'->0 ?& array['user_id','display_name','phone','email','membership_tier','deleted','is_test','reason','until','active','banned_at','banned_by','banned_by_name'])::text::char(1)")"
L0=$(LOGN)
ok "해제: removed 1 · 다시 부르면 0 · 기록 ban_clear 1줄(지운 값이 남는다)" "1/0/1|ban_clear|$SU|노쇼 반복" "$(rpc $SU commit "public.taam_member_ban_clear('$G1')" "r->>'removed'")/$(rpc $SU commit "public.taam_member_ban_clear('$G1')" "r->>'removed'")/$(q "select ($(LOGN) - $L0) || '|' || action || '|' || actor || '|' || (detail->>'reason') from public.ticket_hide_log order by id desc limit 1")"
ok "  해제 뒤 홀드가 다시 잡힌다" "hold" "$(hold $G1 G_r1 $G1 $RB)"
$PG -c "select public.taam_member_ban_clear('$G2'); select public.taam_member_ban_clear('$G3');" >/dev/null 2>&1
echo "── G-2. 명단"
ok "검사: 종류 BAD_TYPE · 메모 201자 NOTE_TOO_LONG · 없는 회차 TICKET_NOT_FOUND · 없는 회원 USER_NOT_FOUND · 슈퍼어드민 CANNOT_TARGET_ADMIN" \
  "P0001:BAD_TYPE/P0001:BAD_TYPE/P0001:NOTE_TOO_LONG/P0001:TICKET_NOT_FOUND/P0001:TICKET_NOT_FOUND/P0001:USER_NOT_FOUND/P0001:CANNOT_TARGET_ADMIN" \
  "$(rpc $SU rollback "public.taam_ticket_access_set('G_r1', '$G1', 'deny', null)" "r")/$(rpc $SU rollback "public.taam_ticket_access_set('G_r1', '$G1', null, null)" "r")/$(rpc $SU rollback "public.taam_ticket_access_set('G_r1', '$G1', 'block', repeat('가', 201))" "r")/$(rpc $SU rollback "public.taam_ticket_access_set('NOPE', '$G1', 'block', null)" "r")/$(rpc $SU rollback "public.taam_ticket_access_set(null, '$G1', 'allow', null)" "r")/$(rpc $SU rollback "public.taam_ticket_access_set('G_r1', '$GH', 'block', null)" "r")/$(rpc $SU rollback "public.taam_ticket_access_set('G_r1', '$SU', 'block', null)" "r")"
L0=$(LOGN); U0=$(q "select updated_at from public.ticket_products where id = 'G_r1'"); J0=$(q "select md5((to_jsonb(tp) - 'updated_at')::text) from public.ticket_products tp where id = 'G_r1'")
ok "차단 추가: prev none · changed · counts · 메모는 잘라 적는다" "block/none/true/1/0/[]" "$(rpc $SU commit "public.taam_ticket_access_set('G_r1', '$G1', 'BLOCK', '  요청  ')" "(r->>'type') || '/' || (r->>'prev') || '/' || (r->>'changed') || '/' || (r->'counts'->>'block') || '/' || (r->'counts'->>'allow') || '/' || (r->'warn')::text")"
ok "  표: 누가(호출자)·언제(방금)·메모" "$SU|t|요청" "$(q "select added_by || '|' || (added_at > now() - interval '1 minute')::text::char(1) || '|' || note from public.ticket_access_lists where ticket_id = 'G_r1' and user_id = '$G1'")"
ok "  기록 1줄 list_add · 회차의 updated_at 만 올라감(다른 칸 그대로)" "1|list_add|$SU|G_r1|block|t|t" "$(q "select ($(LOGN) - $L0) || '|' || action || '|' || actor || '|' || ticket_id || '|' || (detail->>'type') from public.ticket_hide_log order by id desc limit 1")|$(q "select (updated_at > '$U0')::text::char(1) from public.ticket_products where id = 'G_r1'")|$([ "$J0" = "$(q "select md5((to_jsonb(tp) - 'updated_at')::text) from public.ticket_products tp where id = 'G_r1'")" ] && echo t)"
ok "  그 회원: 그 회차 홀드 거절 · 다른 회차는 잡힌다 · 내 숨김에 그 회차(다른 회차는 없음)" "P0001:TICKET_NOT_AVAILABLE/hold/tf" "$(hold $G1 G_r1 $G1 $RB)/$(hold $G1 G_r2 $G1 $RB)/$(rpc $G1 rollback "public.taam_my_hidden_tickets()" "((r->'ids') ? 'G_r1')::text::char(1) || ((r->'ids') ? 'G_r2')::text::char(1)")"
L0=$(LOGN)
ok "같은 종류·같은 메모로 다시 → changed false · 기록 없음" "false/0" "$(rpc $SU commit "public.taam_ticket_access_set('G_r1', '$G1', 'block', '요청')" "r->>'changed'")/$(( $(LOGN) - L0 ))"
ok "같은 종류·다른 메모 → 메모만 바뀐다(누가·언제 그대로) · 기록 list_update 1줄" "true/t/1|list_update|요청|새 메모" "$(rpc $SU commit "public.taam_ticket_access_set('G_r1', '$G1', 'block', '새 메모')" "r->>'changed'")/$(q "select (added_at < now() and note = '새 메모')::text::char(1) from public.ticket_access_lists where ticket_id = 'G_r1' and user_id = '$G1'")/$(q "select ($(LOGN) - $L0) || '|' || action || '|' || (detail->>'old_note') || '|' || (detail->>'new_note') from public.ticket_hide_log order by id desc limit 1")"
L0=$(LOGN)
ok "차단 → 전용으로 옮김: prev block · 줄은 하나 · 기록은 뺌+넣음 2줄(둘 다 누가 있음)" "allow/block/true/0/1|1|2|list_remove,list_add|2" "$(rpc $SU commit "public.taam_ticket_access_set('G_r1', '$G1', 'allow', null)" "(r->>'type') || '/' || (r->>'prev') || '/' || (r->>'changed') || '/' || (r->'counts'->>'block') || '/' || (r->'counts'->>'allow')")|$(q "select count(*) from public.ticket_access_lists where ticket_id = 'G_r1' and user_id = '$G1'")|$(( $(LOGN) - L0 ))|$(q "select string_agg(action, ',' order by id) from (select * from public.ticket_hide_log order by id desc limit 2) s")|$(q "select count(*) from (select * from public.ticket_hide_log order by id desc limit 2) s where actor = '$SU'")"
ok "  전용 명단이 생기자 명단 밖 회원 전원이 그 회차를 못 산다 · 명단의 회원은 산다" "P0001:TICKET_NOT_AVAILABLE/hold" "$(hold $G2 G_r1 $G2 $RB)/$(hold $G1 G_r1 $G1 $RB)"
L0=$(LOGN)
ok "none: 줄을 뺀다(prev allow) · 다시 none 은 changed false · 기록 list_remove 1줄" "none/allow/true/false/1" "$(rpc $SU commit "public.taam_ticket_access_set('G_r1', '$G1', 'none', null)" "(r->>'type') || '/' || (r->>'prev') || '/' || (r->>'changed')")/$(rpc $SU commit "public.taam_ticket_access_set('G_r1', '$G1', 'none', null)" "r->>'changed'")/$(( $(LOGN) - L0 ))"
ok "none 은 회차가 사라졌어도 된다(정리) — 옛 줄을 뺀다" "true/0" "$(psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('GONE','$G1','block'); select r->>'changed' from (select public.taam_ticket_access_set('GONE', '$G1', 'none', null) as r) s; select count(*) from public.ticket_access_lists where ticket_id = 'GONE'; rollback;" 2>&1 | tr '\n' '/' | sed 's/\/$//')"
ok "옛 두 줄(차단+전용)인 회원을 차단으로 → 전용 줄이 지워지고 하나만 남는다(prev block)" "block/true/1" "$(psql $H -U postgres -d $DB -At -c "begin; select (r->>'prev') || '/' || (r->>'changed') from (select public.taam_ticket_access_set('R_both', '$T', 'block', null) as r) s; select count(*) from public.ticket_access_lists where ticket_id = 'R_both' and user_id = '$T'; rollback;" 2>&1 | tr '\n' '/' | sed 's/\/$//')"
ok "warn: 그 회차의 관리자(manager) · 제한 중(banned) · 살아 있는 패키지의 회차(package)" "[\"manager\"]/[\"banned\"]/[\"package\"]" "$(rpc $SU rollback "public.taam_ticket_access_set('R_all', '$PT', 'block', null)" "(r->'warn')::text")/$(rpc $SU rollback "public.taam_ticket_access_set('G_r1', '$BAN', 'block', null)" "(r->'warn')::text")/$(rpc $SU rollback "public.taam_ticket_access_set('G_pk', '$G1', 'block', null)" "(r->'warn')::text")"
# 🆕 수정 5차 SRV-2 — 승인 대기 회차의 명단은 대기 명단(ticket_access_staged)에 적고 게시 승인 순간(같은 트랜잭션) 명단으로 옮긴다.
#   수정 3차는 TICKET_PENDING 으로 거절해 「승인 → 명단」 사이에 회차가 모든 회원에게 열렸다(명단 밖 회원이 사서 좌석이 남았다 — 수정 2차 판은 승인 전에 명단을 만들 수 있었다).
ok "[수정5 SRV-2] 승인 대기 회차에 차단·전용을 넣으면 대기 명단에 적힌다 — staged · 명단 표 0 · 대기 2 · 상태 대소문자 무관(Pending)" "true|true|true|0|2" \
  "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_pendX','$RB','B','Pending','2027.06.09','18:00'); create temp table _o as select (public.taam_ticket_access_set('R_pend', '$M', 'allow', null)->>'staged') || '|' || (public.taam_ticket_access_set('R_pend', '$T', 'block', '메모')->>'staged') || '|' || (public.taam_ticket_access_set('R_pendX', '$M', 'allow', null)->>'staged') as v; select v || '|' || (select count(*) from public.ticket_access_lists where ticket_id in ('R_pend','R_pendX')) || '|' || (select count(*) from public.ticket_access_staged where ticket_id = 'R_pend') from _o; rollback;" 2>&1 | tail -1)"
$PG -c "insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_pendS','$RB','B','pending','2027.06.10','18:00'), ('R_pendW','$RA','A','pending','2027.06.11','18:00')" >/dev/null
S1RES=$(rpc $SU commit "public.taam_ticket_access_set('R_pendS', '$M', 'allow', null)" "(r->>'ok') || ':' || (r->>'staged')")
ok "[수정5 SRV-2]   그래도 승인 대기 회차 id 는 안 샌다 — 남의 매장(B)의 승인 대기 회차에 전용을 넣은 뒤: 회원 M 의 ticket_ids_with_allowlist() · 자기 전용 줄 · 명단 밖 T 의 user_can_see_ticket(없는 회차와 같은 답) · A 매장 승인 파트너 PT 의 ticket_ids_with_allowlist() · 대기 명단 직접 읽기(회원·비로그인 42501)" "true:true/0/0/t:t/0/42501/42501" \
  "$S1RES/$(val "$(ses $M rollback "select count(*) from public.ticket_ids_with_allowlist() x where x = 'R_pendS'")")/$(val "$(ses $M rollback "select count(*) from public.ticket_access_lists where ticket_id = 'R_pendS'")")/$(val "$(ses $T rollback "select public.user_can_see_ticket('R_pendS')::text::char(1) || ':' || public.user_can_see_ticket('NOPE')::text::char(1)")")/$(val "$(ses $PT rollback "select count(*) from public.ticket_ids_with_allowlist() x where x = 'R_pendS'")")/$(st "$(ses $M rollback "select count(*) from public.ticket_access_staged")")/$(st "$(ses anon rollback "select count(*) from public.ticket_access_staged")")"
# 매장 A 의 승인 대기 회차 R_pendW — 전용 T(메모) · 차단 M 을 대기 명단에 적고 → 게시 승인(슈퍼어드민 세션의 조건부 UPDATE = 앱 「게시 승인」) → 같은 트랜잭션에서 명단이 된다
L0=$(LOGN)
ok "[수정5 SRV-2] 대기 명단 쓰기: 전용 T(메모) staged · 차단 M staged · 같은 것 다시 → changed false · counts(차단 1 · 전용 1) · 기록 list_add 2줄(detail.staged)" "true:true:true/true:true/false/1:1/2:2" \
  "$(rpc $SU commit "public.taam_ticket_access_set('R_pendW', '$T', 'allow', '전용 메모')" "(r->>'ok') || ':' || (r->>'staged') || ':' || (r->>'changed')")/$(rpc $SU commit "public.taam_ticket_access_set('R_pendW', '$M', 'block', null)" "(r->>'staged') || ':' || (r->>'changed')")/$(rpc $SU commit "public.taam_ticket_access_set('R_pendW', '$M', 'block', null)" "r->>'changed'")/$(rpc $SU rollback "public.taam_ticket_access_set('R_pendW', '$M', 'block', null)" "(r->'counts'->>'block') || ':' || (r->'counts'->>'allow')")/$(( $(LOGN) - L0 )):$(q "select count(*) from (select * from public.ticket_hide_log order by id desc limit 2) x where action = 'list_add' and (detail->>'staged')::boolean and actor = '$SU'")"
ok "[수정5 SRV-2]   회차 명단·건수·회원별 명단이 대기 줄을 싣는다(staged true · pending · staging) · 회원 M 의 숨김 답에는 없다(승인 대기)" "true|true|1|1|true|전용 메모/{\"allow\": 1, \"block\": 1}/t/f" \
  "$(rpc $SU rollback "public.taam_ticket_access_list('R_pendW')" "(r->>'pending') || '|' || (r->>'staging') || '|' || jsonb_array_length(r->'block') || '|' || jsonb_array_length(r->'allow') || '|' || (r->'allow'->0->>'staged') || '|' || (r->'allow'->0->>'note')")/$(rpc $SU rollback "public.taam_ticket_access_counts(array['R_pendW'])" "(r->'counts'->'R_pendW')::text")/$(rpc $SU rollback "public.taam_member_hidden_tickets('$T')" "coalesce((select (e->>'staged')::boolean::text::char(1) from jsonb_array_elements(r->'lists') e where e->>'ticket_id' = 'R_pendW'), 'x')")/$(rpc $M rollback "public.taam_my_hidden_tickets()" "((r->'ids') ? 'R_pendW')::text::char(1)")"
L0=$(LMX)
ok "[수정5 SRV-2] 게시 승인(슈퍼어드민 세션 · pending → active) 순간 대기 명단이 명단이 된다 — 명단 2 · 대기 0 · 전용 T 의 누가 = 적은 슈퍼어드민 · 메모 그대로 · 기록은 list_add 2(대기 지우기는 안 적음)" "active/2/0/$SU|전용 메모/2|0" \
  "$(val "$(ses $SU commit "update public.ticket_products set status = 'active' where id = 'R_pendW' and status = 'pending' returning status")")/$(q "select count(*) from public.ticket_access_lists where ticket_id = 'R_pendW'")/$(q "select count(*) from public.ticket_access_staged where ticket_id = 'R_pendW'")/$(q "select added_by || '|' || note from public.ticket_access_lists where ticket_id = 'R_pendW' and user_id = '$T'")/$(q "select count(*) filter (where action = 'list_add') || '|' || count(*) filter (where action = 'list_remove') from public.ticket_hide_log where id > $L0 and ticket_id = 'R_pendW'")"
ok "[수정5 SRV-2]   승인 직후부터 명단대로 — 차단 M 거절 · 전용 밖 MX 거절 · 전용 T 홀드 · M 의 숨김 답에 그 회차 · 회차 명단은 staged false(pending false)" "P0001:TICKET_NOT_AVAILABLE/P0001:TICKET_NOT_AVAILABLE/hold/t/false|false" \
  "$(hold $M R_pendW)/$(hold $MX R_pendW)/$(hold $T R_pendW)/$(rpc $M rollback "public.taam_my_hidden_tickets()" "((r->'ids') ? 'R_pendW')::text::char(1)")/$(rpc $SU rollback "public.taam_ticket_access_list('R_pendW')" "(r->>'pending') || '|' || (r->'allow'->0->>'staged')")"
ok "[수정5 SRV-2] 대기 명단 빼기(none) · 종류 바꾸기(차단 → 전용: 한 줄 · prev block) · 승인 대기 회차의 옛 명단 표 줄은 대기 명단으로 바뀐다" "block:true:0/allow:block:1/0:1" \
  "$(psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_pendN','$RA','A','pending','2027.06.13','18:00'); select public.taam_ticket_access_set('R_pendN', '$M', 'block', null) is not null; create temp table _o as select public.taam_ticket_access_set('R_pendN', '$M', 'none', null) as r; select (r->>'prev') || ':' || (r->>'changed') || ':' || (select count(*) from public.ticket_access_staged where ticket_id = 'R_pendN') from _o; rollback;" 2>&1 | tail -1)/$(psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_pendN','$RA','A','pending','2027.06.13','18:00'); select public.taam_ticket_access_set('R_pendN', '$M', 'block', null) is not null; create temp table _o as select public.taam_ticket_access_set('R_pendN', '$M', 'allow', null) as r; select (select access_type from public.ticket_access_staged where ticket_id = 'R_pendN' and user_id = '$M') || ':' || (r->>'prev') || ':' || (select count(*) from public.ticket_access_staged where ticket_id = 'R_pendN') from _o; rollback;" 2>&1 | tail -1)/$(psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_pendN','$RA','A','pending','2027.06.13','18:00'); insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_pendN','$M','allow'); select public.taam_ticket_access_set('R_pendN', '$M', 'block', null) is not null; select (select count(*) from public.ticket_access_lists where ticket_id = 'R_pendN') || ':' || (select count(*) from public.ticket_access_staged where ticket_id = 'R_pendN'); rollback;" 2>&1 | tail -1)"
L0=$(LMX)
ok "[수정5 SRV-2] 승인 대기 회차를 지우면(거절) 대기 명단도 지운다 · 기록 list_remove(reason round_deleted)" "0/1|round_deleted" \
  "$(psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_pendD','$RA','A','pending','2027.06.14','18:00'); select public.taam_ticket_access_set('R_pendD', '$M', 'block', null) is not null; delete from public.ticket_products where id = 'R_pendD'; select count(*) from public.ticket_access_staged where ticket_id = 'R_pendD'; commit;" 2>&1 | tail -1)/$(q "select count(*) || '|' || max(detail->>'reason') from public.ticket_hide_log where id > $L0 and ticket_id = 'R_pendD' and action = 'list_remove'")"
# 🆕 수정 6차 L2 — 대기 명단 표에 auth.users FK 가 없다: 계정이 없는 회원은 넣을 때 막고(USER_NOT_FOUND) · 그 사이 지워진 계정의 대기 줄은
#   승인 때 옮기지 않고 지운다(승인은 성공) · 수정 5차 판으로 이미 만든 표(FK 있음)는 다시 돌리면 FK 가 빠진다
ok "[수정6 L2] 대기 명단: 계정 없는 회원 USER_NOT_FOUND · 넣은 뒤 계정이 지워져도 게시 승인 성공 · 그 회원 명단 0 · 대기 0 · 다른 회원(M)은 명단으로" "P0001:USER_NOT_FOUND/active|0|0|1" \
  "$(val "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_pendU','$RA','A','pending','2027.06.17','18:00'); insert into public.profiles(id, display_name, role) values ('a0000000-0000-4000-8000-00000000ff01', 'x', 'member'); select public.taam_ticket_access_set('R_pendU', 'a0000000-0000-4000-8000-00000000ff01', 'block', null); rollback;" 2>&1)")/$(psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_pendU','$RA','A','pending','2027.06.17','18:00'); select public.taam_ticket_access_set('R_pendU', '$G4', 'block', null) is not null; select public.taam_ticket_access_set('R_pendU', '$M', 'block', null) is not null; delete from auth.users where id = '$G4'; update public.ticket_products set status = 'active' where id = 'R_pendU'; select (select status from public.ticket_products where id = 'R_pendU') || '|' || (select count(*) from public.ticket_access_lists where ticket_id = 'R_pendU' and user_id = '$G4') || '|' || (select count(*) from public.ticket_access_staged where ticket_id = 'R_pendU') || '|' || (select count(*) from public.ticket_access_lists where ticket_id = 'R_pendU' and user_id = '$M'); rollback;" 2>&1 | tail -1)"
ok "[수정6 L2] 수정 5차 판으로 만든 대기 명단 표(auth.users FK)는 이 파일을 다시 돌리면 FK 가 빠진다" "FKN=0" \
  "$(psql $H -U postgres -d $DB -At -X -v ON_ERROR_STOP=1 -c "begin" -c "alter table public.ticket_access_staged add constraint th_r5_fk foreign key (user_id) references auth.users(id) on delete cascade" -f $MIG -c "select 'FKN=' || count(*) from pg_constraint where conrelid = 'public.ticket_access_staged'::regclass and contype = 'f'" -c "rollback" 2>&1 | grep -o 'FKN=[0-9]*')"
# 엇갈림 — 대기 명단 쓰기와 게시 승인이 동시에: 명단 쓰기가 회차 줄을 공유 잠금으로 잡아 승인이 기다리고, 승인이 먼저면 명단 쓰기가 기다렸다가 명단 표에 쓴다
$PG -c "insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_pendL','$RA','A','pending','2027.06.15','18:00'), ('R_pendL2','$RA','A','pending','2027.06.16','18:00')" >/dev/null
( psql $H -U taam_t_authn -d $DB -At -c "begin; set local role authenticated; set local taam.uid = '$SU'; select public.taam_ticket_access_set('R_pendL', '$M', 'block', null)->>'staged'; select pg_sleep(2); commit;" > $OUT/lockA.txt 2>&1 ) &
sleep 0.7
LB=$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "set lock_timeout = '400ms'; update public.ticket_products set status = 'active' where id = 'R_pendL';" 2>&1)
wait
LB2=$(psql $H -U postgres -d $DB -At -c "update public.ticket_products set status = 'active' where id = 'R_pendL' returning status" 2>&1 | head -1)
( psql $H -U postgres -d $DB -At -c "begin; update public.ticket_products set status = 'active' where id = 'R_pendL2'; select pg_sleep(1.5); commit;" >/dev/null 2>&1 ) &
sleep 0.5
LC=$(psql $H -U taam_t_authn -d $DB -At -c "begin; set local role authenticated; set local taam.uid = '$SU'; select public.taam_ticket_access_set('R_pendL2', '$M', 'block', null)->>'staged'; commit;" 2>&1 | grep -E '^(true|false)$')
wait
ok "[수정5 SRV-2] 엇갈림 — 명단 쓰기가 먼저면 승인이 기다린다(잠금 55P03) · 그 뒤 승인이 옮긴다(명단 1 · 대기 0) / 승인이 먼저면 명단 쓰기가 기다렸다가 명단 표에(staged false · 명단 1 · 대기 0)" "true/55P03/active/1:0/false/1:0" \
  "$(grep -E '^(true|false)$' $OUT/lockA.txt)/$(st "$LB")/$LB2/$(q "select (select count(*) from public.ticket_access_lists where ticket_id = 'R_pendL') || ':' || (select count(*) from public.ticket_access_staged where ticket_id = 'R_pendL')")/$LC/$(q "select (select count(*) from public.ticket_access_lists where ticket_id = 'R_pendL2') || ':' || (select count(*) from public.ticket_access_staged where ticket_id = 'R_pendL2')")"
$PG -c "delete from public.ticket_access_lists where ticket_id in ('R_pendS','R_pendW','R_pendL','R_pendL2'); delete from public.ticket_access_staged where ticket_id in ('R_pendS','R_pendW','R_pendL','R_pendL2'); delete from public.tickets where ticket_product_id in ('R_pendW'); delete from public.ticket_products where id in ('R_pendS','R_pendW','R_pendL','R_pendL2')" >/dev/null 2>&1   # 뒤 검사에 안 남게
ok "[수정3 RULE-1] 한 건 확인에 manager — 그 회차 관리자(승인 파트너 PT · 차단 줄이 있어도) true · 회원 M false · 남의 매장 회차에서 PT false" "false|true/false|false/false" \
  "$(rpc $SU rollback "public.taam_ticket_hidden_check('R_all', '$PT')" "(r->>'hidden') || '|' || (r->>'manager')")/$(rpc $SU rollback "public.taam_ticket_hidden_check('R_all', '$M')" "(r->>'hidden') || '|' || (r->>'manager')")/$(rpc $SU rollback "public.taam_ticket_hidden_check('R_B', '$PT')" "r->>'manager'")"
ok "[수정3 RULE-1] 통계 managers = 그 회차 관리자 수(R_all: 승인 파트너 PT · PB — PB 는 이용 제한 중이어도 관리자라 보인다) · 남의 매장 R_B 0(대기·정지 파트너는 관리자 아님)" "2/0" \
  "$(rpc $SU rollback "public.taam_ticket_audience_stats('R_all')" "r->>'managers'")/$(rpc $SU rollback "public.taam_ticket_audience_stats('R_B')" "r->>'managers'")"
fa(){ # fa <고를 uid> — 새 회차(RA)에 첫 전용 회원을 넣기 전·뒤의 통계: 「전 visible : managers : 뒤 visible」
  psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_products(id, rest_id, rest_name, status, date, time) values ('R_fa','$RA','A','active','2027.07.01','18:00'); select (s->>'visible') || ':' || (s->>'managers') from (select public.taam_ticket_audience_stats('R_fa') as s) x; select public.taam_ticket_access_set('R_fa', '$1', 'allow', null) is not null; select public.taam_ticket_audience_stats('R_fa')->>'visible'; rollback;" 2>&1 | grep -v '^t$' | tr '\n' ':' | sed 's/:$//'; }
FA_M=$(fa $M); FA_T=$(fa $TST)
ok "[수정3 RULE-1] 첫 전용 회원을 넣은 뒤 남는 수 = 관리자 + (고른 회원이 셈에 드는 회원이면 1) — 회원 M: managers+1 · 테스트 계정: managers(셈 밖이라 빼지 않는다) → 앱 확인창의 「visible − managers − 1/0」" "t/t" \
  "$(echo "$FA_M" | awk -F: '{ print ($3 == $2 + 1) ? "t" : "f(" $0 ")" }')/$(echo "$FA_T" | awk -F: '{ print ($3 == $2) ? "t" : "f(" $0 ")" }')"
ok "서버(postgres)가 넣으면 누가 = null" "t" "$(psql $H -U postgres -d $DB -At -c "begin; select public.taam_ticket_access_set('G_r2', '$G2', 'block', null) is not null; select added_by is null from public.ticket_access_lists where ticket_id = 'G_r2' and user_id = '$G2'; rollback;" 2>&1 | tail -1)"
$PG -c "select public.taam_ticket_access_set('G_r1', '$G1', 'block', '메모-G1'); select public.taam_ticket_access_set('G_r1', '$G2', 'allow', null); select public.taam_ticket_access_set('G_pk', '$G3', 'block', null);" >/dev/null 2>&1
ok "회차 명단: 회차 정보 · 차단 1 · 전용 1 · 줄의 키 · 패키지 없음" "G_r1|B|2027.05.01|18:00||1|1|이름-G1|메모-G1|t|null" \
  "$(rpc $SU rollback "public.taam_ticket_access_list('G_r1')" "(r->>'ticket_id') || '|' || (r->>'rest_name') || '|' || (r->>'date') || '|' || (r->>'time') || '|' || (r->>'min_tier') || '|' || jsonb_array_length(r->'block') || '|' || jsonb_array_length(r->'allow') || '|' || (r->'block'->0->>'display_name') || '|' || (r->'block'->0->>'note') || '|' || (r->'block'->0 ?& array['user_id','display_name','phone','email','membership_tier','deleted','is_test','banned','manager','note','added_at','added_by','added_by_name'])::text::char(1) || '|' || (r->'package')::text")"
ok "회차 명단: 패키지 회차면 패키지(id·이름·회차들) · 없는 회차 TICKET_NOT_FOUND · 줄의 banned·manager 표시" "PKG|패키지G|[\"G_pk\", \"G_pk2\"]/P0001:TICKET_NOT_FOUND/true|true" \
  "$(rpc $SU rollback "public.taam_ticket_access_list('G_pk')" "(r->'package'->>'id') || '|' || (r->'package'->>'title') || '|' || (r->'package'->'round_ids')::text")/$(rpc $SU rollback "public.taam_ticket_access_list('NOPE')" "r")/$(rpc $SU rollback "public.taam_ticket_access_list('R_all')" "(r->'block'->0->>'manager')")|$(psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('G_r2','$BAN','block'); select r->'block'->0->>'banned' from (select public.taam_ticket_access_list('G_r2') as r) s; rollback;" 2>&1 | tail -1)"
ok "건수: 줄이 있는 회차만 · 고른 회차만 · 활성 제한 수 · 501개 TOO_MANY" "{\"allow\": 1, \"block\": 1}|t|1|3|P0001:TOO_MANY" \
  "$(rpc $SU rollback "public.taam_ticket_access_counts(null)" "(r->'counts'->'G_r1')::text || '|' || (not (r->'counts' ? 'G_r2'))::text::char(1)")|$(rpc $SU rollback "public.taam_ticket_access_counts(array['G_r1','R_all','NOPE'])" "(select count(*) from jsonb_object_keys(r->'counts')) - 1")|$(rpc $SU rollback "public.taam_ticket_access_counts(array['G_r1'])" "r->>'bans_active'")|$(rpc $SU rollback "public.taam_ticket_access_counts((select array_agg('x' || g) from generate_series(1, 501) g))" "r")"
echo "── G-3. 통계 · 회원별 · 숨김 대상 · 한 건"
ok "통계(G_r1 · 전용 명단 1명): 대상 = 탈퇴·슈퍼어드민·테스트 제외 · 보임+숨김 = 대상 · 사유별 합 = 숨김" "t|t|t|1" \
  "$(rpc $SU rollback "public.taam_ticket_audience_stats('G_r1')" "((r->>'members')::int = (select count(*) from public.profiles p where p.deleted_at is null and p.role <> 'super_admin' and not p.is_test))::text::char(1) || '|' || ((r->>'visible')::int + (r->>'hidden')::int = (r->>'members')::int)::text::char(1) || '|' || ((select sum(v::int) from jsonb_each_text(r->'why') e(k, v)) = (r->>'hidden')::int)::text::char(1) || '|' || (r->>'visible')")"
ok "통계(G_r1): 사유 = 제한 3(BAN·PB·BT) · 차단 1(G1) · 전용 밖 나머지 — 키 여섯" "3/1/t/allow_other,audience_tier,audience_visit,ban,block,package" \
  "$(rpc $SU rollback "public.taam_ticket_audience_stats('G_r1')" "(r->'why'->>'ban') || '/' || (r->'why'->>'block') || '/' || ((r->'why'->>'allow_other')::int > 5)::text::char(1) || '/' || (select string_agg(k, ',' order by k) from jsonb_object_keys(r->'why') k)")"
ok "통계: 패키지 형제(G_pk2)는 package 1 · 없는 회차 TICKET_NOT_FOUND" "1/P0001:TICKET_NOT_FOUND" "$(rpc $SU rollback "public.taam_ticket_audience_stats('G_pk2')" "r->'why'->>'package'")/$(rpc $SU rollback "public.taam_ticket_audience_stats('NOPE')" "r")"
ok "통계 = 전 회원에 _taam_ticket_hide_why 를 돌린 답(회차 전부)" "" "$(DIFF=""; for r in $(q "select string_agg(id, ' ') from public.ticket_products"); do a=$(rpc $SU rollback "public.taam_ticket_audience_stats('$r')" "(r->>'hidden') || ':' || (r->'why')::text"); b=$(q "select count(*) filter (where w is not null) || ':' || jsonb_build_object('ban', count(*) filter (where w = 'ban'), 'block', count(*) filter (where w = 'block'), 'allow_other', count(*) filter (where w = 'allow_other'), 'audience_tier', count(*) filter (where w = 'audience_tier'), 'audience_visit', count(*) filter (where w = 'audience_visit'), 'package', count(*) filter (where w = 'package'))::text from (select public._taam_ticket_hide_why('$r', p.id) as w from public.profiles p where p.deleted_at is null and p.role <> 'super_admin' and not p.is_test offset 0) s"); [ "$a" = "$b" ] || DIFF="$DIFF $r"; done; echo "$DIFF")"
ok "회원별(T): 제한 없음 · all 아님 · 앞으로의 숨긴 회차(지난 R_past 는 빠짐)와 사유 · 명단 줄 전부 7(지난 것 · 옛 두 줄 포함 · past 표시)" "null|false|f|block|package|audience_visit|7|t" \
  "$(rpc $SU rollback "public.taam_member_hidden_tickets('$T')" "(r->'ban')::text || '|' || (r->>'all') || '|' || (exists (select 1 from jsonb_array_elements(r->'rounds') e where e->>'ticket_id' = 'R_past'))::text::char(1) || '|' || (select e->>'why' from jsonb_array_elements(r->'rounds') e where e->>'ticket_id' = 'R_block') || '|' || (select e->>'why' from jsonb_array_elements(r->'rounds') e where e->>'ticket_id' = 'P1a') || '|' || (select e->>'why' from jsonb_array_elements(r->'rounds') e where e->>'ticket_id' = 'R_cV') || '|' || jsonb_array_length(r->'lists') || '|' || (select (e->>'past')::boolean from jsonb_array_elements(r->'lists') e where e->>'ticket_id' = 'R_past')::text::char(1)")"
ok "회원별(T): rounds(회차:사유) = 앞으로의 회차에 _taam_ticket_hide_why 를 돌린 답 · 키" "$(q "select coalesce(jsonb_agg(tp.id || ':' || public._taam_ticket_hide_why(tp.id, '$T') order by tp.id), '[]'::jsonb)::text from public.ticket_products tp where tp.date >= to_char((now() at time zone 'Asia/Seoul')::date - 1, 'YYYY.MM.DD') and public._taam_ticket_hidden_for(tp.id, '$T')")/t/t" \
  "$(rpc $SU rollback "public.taam_member_hidden_tickets('$T')" "(select coalesce(jsonb_agg((e->>'ticket_id') || ':' || (e->>'why') order by e->>'ticket_id'), '[]'::jsonb) from jsonb_array_elements(r->'rounds') e)::text || '/' || (r->'rounds'->0 ?& array['ticket_id','rest_name','date','time','status','why','note'])::text::char(1) || '/' || (r->'lists'->0 ?& array['ticket_id','type','note','added_at','added_by_name','rest_name','date','time','past'])::text::char(1)")"
ok "회원별: 제한 회원 → all · rounds 빈 배열 · ban(사유·기한·활성·누가) / 기한 지난 제한 → active false · all 아님" "true|0|사유-비밀-BAN|true/false|false" \
  "$(rpc $SU rollback "public.taam_member_hidden_tickets('$BAN')" "(r->>'all') || '|' || jsonb_array_length(r->'rounds') || '|' || (r->'ban'->>'reason') || '|' || (r->'ban'->>'active')")/$(rpc $SU rollback "public.taam_member_hidden_tickets('$BEX')" "(r->'ban'->>'active') || '|' || (r->>'all')")"
ok "회원별: 제한된 파트너 → partner true · all 아님 · 숨긴 회차는 사유 ban/package / 사라진 회차의 줄도 lists 에(이름 null · past) / 없는 회원 USER_NOT_FOUND / user 키" "true|false|ban|package/t/P0001:USER_NOT_FOUND/t" \
  "$(rpc $SU rollback "public.taam_member_hidden_tickets('$PB')" "(r->'user'->>'partner') || '|' || (r->>'all') || '|' || (select e->>'why' from jsonb_array_elements(r->'rounds') e where e->>'ticket_id' = 'R_B') || '|' || (select e->>'why' from jsonb_array_elements(r->'rounds') e where e->>'ticket_id' = 'P3a')")/$(psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('GONE','$G2','block'); select (e->>'rest_name' is null and (e->>'past')::boolean) from (select public.taam_member_hidden_tickets('$G2') as r) s, jsonb_array_elements(r->'lists') e where e->>'ticket_id' = 'GONE'; rollback;" 2>&1 | tail -1)/$(rpc $SU rollback "public.taam_member_hidden_tickets('$GH')" "r")/$(rpc $SU rollback "public.taam_member_hidden_tickets('$T')" "(r->'user' ?& array['user_id','display_name','phone','email','membership_tier','deleted','is_test','role','partner'])::text::char(1)")"
ok "숨김 대상 uid: v · tickets = 실제로 있는 회차 수 · 숨긴 회원이 없는 회차·없는 id 는 안 실림 · 201개 TOO_MANY" "1|2|t|f|f/P0001:TOO_MANY/0|{}" \
  "$(rpc $SU rollback "public.taam_ticket_hidden_uids(array['R_block','R_bad_str','NOPE','R_block'])" "(r->>'v') || '|' || (r->>'tickets') || '|' || (r->'hidden' ? 'R_block')::text::char(1) || '|' || (r->'hidden' ? 'NOPE')::text::char(1) || '|' || (r->'hidden'->'R_block' ? '$M')::text::char(1)")/$(rpc $SU rollback "public.taam_ticket_hidden_uids((select array_agg('x' || g) from generate_series(1, 201) g))" "r")/$(rpc $SU rollback "public.taam_ticket_hidden_uids(null)" "(r->>'tickets') || '|' || (r->'hidden')::text")"
ok "숨김 대상 uid(R_block): 차단 T + 제한 BAN·BT(제한된 파트너 PB 는 자기 매장이라 빠짐) — 탈퇴 회원·슈퍼어드민 없음" "$(q "select jsonb_agg(x order by x)::text from unnest(array['$T','$BAN','$BT']::uuid[]) x")" "$(rpc $SU rollback "public.taam_ticket_hidden_uids(array['R_block'])" "(r->'hidden'->'R_block')::text")"
ok "숨김 대상 uid = 회차 전부 × 회원 전부에 _taam_ticket_hidden_for 를 돌린 답(탈퇴·슈퍼어드민 제외)" "$(q "select coalesce(jsonb_object_agg(s.tid, s.uids), '{}'::jsonb)::text from (select tp.id as tid, jsonb_agg(p.id order by p.id) as uids from public.ticket_products tp cross join public.profiles p where p.deleted_at is null and p.role not in ('super_admin', 'superadmin') and public._taam_ticket_hidden_for(tp.id, p.id) group by tp.id) s")" \
  "$(rpc $SU rollback "public.taam_ticket_hidden_uids((select array_agg(id) from public.ticket_products))" "(r->'hidden')::text")"
ok "숨김 대상 uid: 아무것도 안 걸린 회차만 물으면 규칙을 부르지 않는다(깨져 있어도 답)" "{}" "$(val "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; delete from public.member_bans; $BRK2 select (public.taam_ticket_hidden_uids(array['R_T','R_M','H_rep'])->'hidden')::text; rollback;" 2>&1)")"
ok "한 건 확인: 숨김+사유 · 안 숨김 · 없는 회차" "true|block/false|null/true|no_ticket" "$(rpc $SU rollback "public.taam_ticket_hidden_check('R_block', '$T')" "(r->>'hidden') || '|' || (r->>'why')")/$(rpc $SU rollback "public.taam_ticket_hidden_check('R_block', '$M')" "(r->>'hidden') || '|' || (r->'why')::text")/$(rpc $SU rollback "public.taam_ticket_hidden_check('NOPE', '$M')" "(r->>'hidden') || '|' || (r->>'why')")"
ro(){ val "$($AP -c "begin read only; set local role authenticated; set local taam.uid = '$SU'; select ($1) is not null; rollback;" 2>&1)"; }
ok "읽는 RPC 일곱은 읽기 전용 트랜잭션에서 돈다" "t/t/t/t/t/t/t" "$(ro "public.taam_member_bans_list()")/$(ro "public.taam_ticket_access_list('G_r1')")/$(ro "public.taam_ticket_access_counts(null)")/$(ro "public.taam_ticket_audience_stats('G_r1')")/$(ro "public.taam_member_hidden_tickets('$T')")/$(ro "public.taam_ticket_hidden_uids(array['G_r1'])")/$(ro "public.taam_ticket_hidden_check('G_r1', '$T')")"
ok "쓰는 RPC 셋은 volatile(읽기 전용에서 거절 25006)" "25006/25006/25006" "$(st "$($AP -c "begin read only; set local role authenticated; set local taam.uid = '$SU'; select public.taam_member_ban_set('$GX', 'x', null); rollback;" 2>&1)")/$(st "$($AP -c "begin read only; set local role authenticated; set local taam.uid = '$SU'; insert into public.member_bans(user_id) values ('$GX'); select public.taam_member_ban_clear('$GX'); rollback;" 2>&1 | grep -v 'permission denied' ; $AP -c "begin; set local role authenticated; set local taam.uid = '$SU'; select public.taam_member_ban_set('$GX', 'x', null); commit;" >/dev/null 2>&1; $AP -c "begin read only; set local role authenticated; set local taam.uid = '$SU'; select public.taam_member_ban_clear('$GX'); rollback;" 2>&1)")/$(st "$($AP -c "begin read only; set local role authenticated; set local taam.uid = '$SU'; select public.taam_ticket_access_set('G_r2', '$GX', 'block', null); rollback;" 2>&1)")"
echo "── G-4. 새로고침 신호 · 기록 실패 방향 · 계정 삭제"
PEND0=$(q "select updated_at from public.ticket_products where id = 'R_pend'")
$PG -c "update public.ticket_products set updated_at = now() + interval '1 hour' where id = 'R_pend'; update public.ticket_products set updated_at = now() + interval '30 minutes' where id = 'G_r2'" >/dev/null
J0=$(q "select md5(string_agg((to_jsonb(tp) - 'updated_at')::text, '|' order by tp.id)) from public.ticket_products tp"); U0=$(q "select md5(string_agg(tp.id || tp.updated_at::text, '|' order by tp.id)) from public.ticket_products tp where tp.id <> 'G_r2'")
ok "제한 해제의 신호: 가장 최근에 바뀐 회차(승인 대기 제외) 하나의 updated_at 만 · 다른 칸·다른 회차 그대로" "1/t/t/t" "$(rpc $SU commit "public.taam_member_ban_clear('$GX')" "r->>'removed'")/$(q "select (updated_at > now() - interval '1 minute' and updated_at < now() + interval '1 minute')::text::char(1) from public.ticket_products where id = 'G_r2'")/$([ "$J0" = "$(q "select md5(string_agg((to_jsonb(tp) - 'updated_at')::text, '|' order by tp.id)) from public.ticket_products tp")" ] && echo t)/$([ "$U0" = "$(q "select md5(string_agg(tp.id || tp.updated_at::text, '|' order by tp.id)) from public.ticket_products tp where tp.id <> 'G_r2'")" ] && echo t)"
$PG -c "update public.ticket_products set updated_at = '$PEND0' where id = 'R_pend'" >/dev/null
NT0=$(q "select count(*) from public.notifications"); AB0=$(q "select md5(string_agg(tp.id || ':' || tp.status || ':' || coalesce(tp.approved_by::text, '') || ':' || coalesce(tp.approved_at::text, ''), '|' order by tp.id)) from public.ticket_products tp")
ok "신호는 라이브 회차 트리거(enforce_ticket_approval · approval_notify)를 지난다 — 슈퍼어드민·서버·service_role 셋 다 성공 · 상태·승인 도장 그대로 · 알림 0" "true/1/1/t/0" \
  "$(rpc $SU commit "public.taam_ticket_access_set('G_r2', '$G2', 'block', null)" "r->>'changed'")/$(q "select (public.taam_ticket_access_set('G_r2', '$G2', 'none', null)->>'changed')::boolean::int")/$(rpc service commit "public.taam_member_ban_set('$G2', '신호 점검', null)" "(r->>'changed')::boolean::int")/$([ "$AB0" = "$(q "select md5(string_agg(tp.id || ':' || tp.status || ':' || coalesce(tp.approved_by::text, '') || ':' || coalesce(tp.approved_at::text, ''), '|' order by tp.id)) from public.ticket_products tp")" ] && echo t)/$(( $(q "select count(*) from public.notifications") - NT0 ))"
$PG -c "select public.taam_member_ban_clear('$G2')" >/dev/null 2>&1
NOUP="create function public._th_noup() returns trigger language plpgsql as \$f\$ begin raise exception 'no update today'; end \$f\$; create trigger zz_noup before update on public.ticket_products for each row execute function public._th_noup();"
O=$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $NOUP set local taam.uid = '$SU'; set local role authenticated; select (r->>'ok') || '/' || (r->>'changed') from (select public.taam_ticket_access_set('G_r2', '$GX', 'block', null) as r) s; select (r->>'ok') || '/' || (r->>'changed') from (select public.taam_member_ban_set('$GX', 'x', null) as r) s; reset role; select count(*) from public.ticket_access_lists where ticket_id = 'G_r2' and user_id = '$GX'; rollback;" 2>&1)
ok "신호가 실패해도(회차 갱신이 막힘) 명단·제한 설정은 된다 + 경고" "true/true|true/true|1|2" "$(echo "$O" | grep -v -E 'WARNING|CONTEXT|LOCATION|PL/pgSQL|SQL statement' | tr '\n' '|' | sed 's/|$//')|$(echo "$O" | grep -c 'WARNING:.*화면 새로고침 신호 실패')"
NOLOG="alter table public.ticket_hide_log rename to ticket_hide_log_x;"
ok "기록을 못 남기면 제한 걸기·명단 넣기는 실패한다(기록 없는 제한을 만들지 않는다)" "42P01/42P01" "$(st "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $NOLOG select public.taam_member_ban_set('$GX', 'x', null); rollback;" 2>&1)")/$(st "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $NOLOG select public.taam_ticket_access_set('G_r2', '$GX', 'block', null); rollback;" 2>&1)")"
$PG -c "select public.taam_member_ban_set('$GX', '지울 회원', null); select public.taam_ticket_access_set('G_r2', '$GX', 'block', '지울 줄');" >/dev/null 2>&1
O=$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $NOLOG select r->>'removed' from (select public.taam_member_ban_clear('$GX') as r) s; select r->>'changed' from (select public.taam_ticket_access_set('G_r2', '$GX', 'none', null) as r) s; update public.ticket_products set audience = '{\"mode\":\"conditions\",\"tiers\":[\"M\"]}' where id = 'G_r2' returning id; rollback;" 2>&1)
ok "기록을 못 남겨도 해제·줄 빼기·회차의 공개 대상 저장은 된다 + 경고 셋" "1|true|G_r2|3" "$(echo "$O" | grep -v -E 'WARNING|CONTEXT|LOCATION|PL/pgSQL|SQL statement' | tr '\n' '|' | sed 's/|$//')|$(echo "$O" | grep -c 'WARNING:.*감사 기록 실패')"
L0=$(LOGN)
ok "계정 삭제(auth.users 삭제 → 제한·명단 줄 연쇄 삭제)가 된다 · 기록 2줄(누가 = null)" "0/0/2/ban_clear,list_remove/2" "$($PG -c "delete from auth.users where id = '$GX'" >/dev/null 2>&1; q "select count(*) from public.member_bans where user_id = '$GX'")/$(q "select count(*) from public.ticket_access_lists where user_id = '$GX'")/$(( $(LOGN) - L0 ))/$(q "select string_agg(action, ',' order by action) from (select * from public.ticket_hide_log order by id desc limit 2) s")/$(q "select count(*) from (select * from public.ticket_hide_log order by id desc limit 2) s where actor is null and user_id = '$GX'")"
ok "계정 삭제는 기록 표가 고장 나 있어도 된다" "0" "$(psql $H -U postgres -d $DB -At -c "begin; $NOLOG delete from auth.users where id = '$G3'; select count(*) from auth.users where id = '$G3'; rollback;" 2>&1 | tail -1)"
L0=$(LOGN)
ok "회차의 공개 대상 저장(슈퍼어드민의 직접 UPDATE — 종전 화면)이 기록된다: audience_set · 누가 · 옛값·새값 / 값이 같으면 기록 없음 / 다른 칸 저장은 기록 없음" "1|audience_set|$SU|G_r2|null|conditions/0/0" \
  "$(psql $H -U postgres -d $DB -At -c "begin; set local taam.uid = '$SU'; update public.ticket_products set audience = '{\"mode\":\"conditions\",\"tiers\":[\"M\"]}' where id = 'G_r2'; commit;" >/dev/null 2>&1; q "select ($(LOGN) - $L0) || '|' || action || '|' || actor || '|' || ticket_id || '|' || (detail->'old')::text || '|' || (detail->'new'->>'mode') from public.ticket_hide_log order by id desc limit 1")/$(L1=$(LOGN); $PG -c "update public.ticket_products set audience = '{\"mode\":\"conditions\",\"tiers\":[\"M\"]}' where id = 'G_r2'" >/dev/null; echo $(( $(LOGN) - L1 )))/$(L1=$(LOGN); $PG -c "update public.ticket_products set rest_name = 'B' where id = 'G_r2'" >/dev/null; echo $(( $(LOGN) - L1 )))"
$PG -c "update public.ticket_products set audience = null where id = 'G_r2'" >/dev/null
ok "기록의 action 은 정해진 일곱 가지뿐(제약)" "23514" "$(st "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "insert into public.ticket_hide_log(action) values ('other')" 2>&1)")"
ok "표 제약: 명단 메모 201자 · 제한 사유 201자는 서버 호출이어도 못 넣는다" "23514/23514" "$(st "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "insert into public.ticket_access_lists(ticket_id, user_id, access_type, note) values ('G_r2','$G2','block', repeat('가', 201))" 2>&1)")/$(st "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "insert into public.member_bans(user_id, reason) values ('$G2', repeat('가', 201))" 2>&1)")"

echo "── H. 기대는 것들 — 취소표 수신자 · 인원수 · 재구매 해제 대상"
rest(){ # rest <회차> — 취소표 이벤트를 하나 넣고 수신자(member_ids)를 받는다(되돌린다)
  psql $H -U postgres -d $DB -At -c "begin; insert into public.ticket_restock_events(ticket_product_id) values ('$1'); select (r->'rows'->0->'member_ids')::text from (select public.taam_ticket_restock_process(5) as r) s; rollback;" 2>&1 | tail -1; }
RS=$(rest R_block)
ok "취소표(R_block): 차단 T · 제한 BAN·BT 는 안 받는다 · M·REG 는 받는다 · 제한된 파트너 PB 는 자기 매장이라 받는다" "f/f/f/t/t/t" "$(q "select ('$RS'::jsonb ? '$T')::text::char(1) || '/' || ('$RS'::jsonb ? '$BAN')::text::char(1) || '/' || ('$RS'::jsonb ? '$BT')::text::char(1) || '/' || ('$RS'::jsonb ? '$M')::text::char(1) || '/' || ('$RS'::jsonb ? '$REG')::text::char(1) || '/' || ('$RS'::jsonb ? '$PB')::text::char(1)")"
RS=$(rest R_allow)
ok "취소표(R_allow · 전용 명단): 명단의 T 만(+ 그 매장 파트너) — 명단 밖 M 은 안 받는다" "t/f/t" "$(q "select ('$RS'::jsonb ? '$T')::text::char(1) || '/' || ('$RS'::jsonb ? '$M')::text::char(1) || '/' || ('$RS'::jsonb ? '$PT')::text::char(1)")"
RS=$(rest R_M)
ok "취소표(R_M · M 전용): 등급 단계가 살아 있다 — T 는 안 받고 M 은 받는다(포장 = 등급 포함)" "f/t" "$(q "select ('$RS'::jsonb ? '$T')::text::char(1) || '/' || ('$RS'::jsonb ? '$M')::text::char(1)")"
ok "인원수(R_block · 슈퍼어드민): 프로필(슈퍼어드민 제외) − 차단 T − 제한 BAN·BT" "$(q "select count(*) - 3 from public.profiles where role <> 'super_admin'")" "$(val "$(ses $SU rollback "select public.taam_ticket_audience_count('R_block')")")"
# 재구매 해제 대상: H_rep(2027.02.20 · A 매장 90일) — 2027.01.10 에 A 매장 방문 예정인 회원 셋
$PG >/dev/null <<SQL
insert into public.ticket_products(id, rest_id, rest_name, date, time, repurchase_open) values ('H_prev','$RA','A','2027.01.10','18:00', false);
insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id) values
 ('$M','$RA','H_prev','2027-01-10','active','INV-h-m'), ('$G1','$RA','H_prev','2027-01-10','active','INV-h-g1'), ('$G2','$RA','H_prev','2027-01-10','active','INV-h-g2');
update public.ticket_products set repurchase_open = true where id = 'H_rep';
select public.taam_ticket_access_set('H_rep', '$G1', 'block', null);
SQL
ok "재구매 해제 대상(H_rep): 차단된 G1 은 빠지고 M·G2 만(슈퍼어드민 호출)" "$(q "select string_agg(x::text, ',' order by x) from unnest(array['$M','$G2']::uuid[]) x")" "$(val "$(ses $SU rollback "select string_agg(user_id::text, ',' order by user_id) from public.taam_repurchase_release_targets('H_rep')")")"
ok "재구매 해제 대상: 이용 제한을 걸면 그 회원도 빠진다 · 회원이 부르면 종전대로 거절" "$G2/42501" "$(psql $H -U postgres -d $DB -At -c "begin; insert into public.member_bans(user_id, reason) values ('$M','x'); select string_agg(user_id::text, ',' order by user_id) from public.taam_repurchase_release_targets('H_rep'); rollback;" 2>&1 | tail -1)/$(st "$(ses $T rollback "select count(*) from public.taam_repurchase_release_targets('H_rep')")")"
ok "매일 크론(taam_notify_repurchase_released · postgres): 알림은 M·G2 에게만 — 숨긴 G1 에게는 안 간다" "2/0" "$(psql $H -U postgres -d $DB -At -c "begin; select public.taam_notify_repurchase_released(); select count(*) from public.notifications where type = 'repurchase_released' and user_id = '$G1'; rollback;" 2>&1 | tr '\n' '/' | sed 's/\/$//')"

echo "── H-2. [수정1 R4-1] 파트너 「예약 · 회원 조회」 방문 수 = 공개 대상 조건과 같은 셈"
PV="insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, visit_status, extra_data) values
 ('$N_','$RA','R_all','2026.10.01','active','OLD-pv1', 1000, 'attended', null),
 ('$N_','$RA','R_all','2026.10.01','cancelled','OLD-pv2', 1000, null, '{\"deposit_return\":{\"type\":\"returned\"},\"super_admin_processed_at\":\"2026-10-05T03:00:00Z\"}'),
 ('$N_','$RA','R_all','2026.10.01','cancelled','OLD-pv3', 1000, null, null),
 ('$N_','$RA','R_all','2026.10.01','active','OLD-pv4', 1000, null, '{\"deposit_return\":{\"type\":\"returned\",\"early\":true},\"super_admin_processed_at\":\"2026-10-01T03:00:00Z\"}');"
pt(){ # pt <세션 uid> "<r 로 쓴 식>" "<함수 호출>" — 방문 줄 넷을 넣고 그 세션으로 부른다(되돌린다)
  val "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $PV set local role authenticated; set local taam.uid = '$1'; select $2 from (select $3 as r) s; rollback;" 2>&1)"; }
ok "회원 팝업 stats: 방문 = 방문 완료 1 + 방문 후 반환 1 = 2 · 취소 = 그냥 취소 1(방문 후 반환은 「취소」에서 빠진다) · 노쇼 0" "2/1/0" \
  "$(pt $SU "(r->'stats'->>'visits') || '/' || (r->'stats'->>'cancels') || '/' || (r->'stats'->>'no_shows')" "public.taam_partner_member('$RA', '$N_')")"
ok "  그 방문 수 = 공개 대상 조건이 쓰는 셈(taam_visit_count) · 그 매장 승인 파트너도 같은 수를 본다" "2/2" \
  "$(pt $SU "(r->'stats'->>'visits')::int - public.taam_visit_count('$N_', '$RA') + 2" "public.taam_partner_member('$RA', '$N_')")/$(pt $PT "r->'stats'->>'visits'" "public.taam_partner_member('$RA', '$N_')")"
ok "  줄 표시 visit_counted: 방문 완료 · 방문 후 반환만(그냥 취소 · 조기 반환은 없음)" "OLD-pv1,OLD-pv2" \
  "$(pt $SU "(select string_agg(e->>'pid', ',' order by e->>'pid') from jsonb_array_elements(r->'rows') e where (e->>'visit_counted')::boolean)" "public.taam_partner_member('$RA', '$N_')")"
ok "예약 목록 거름: 「방문」 = 방문 완료 · 방문 후 반환 / 「취소」 = 그냥 취소만" "OLD-pv1,OLD-pv2|OLD-pv3" \
  "$(pt $SU "(select string_agg(e->>'pid', ',' order by e->>'pid') from jsonb_array_elements(r->'rows') e where e->>'pid' like 'OLD-pv%')" "public.taam_partner_reservations('$RA', null, null, null, 'visited')")|$(pt $SU "(select string_agg(e->>'pid', ',' order by e->>'pid') from jsonb_array_elements(r->'rows') e where e->>'pid' like 'OLD-pv%')" "public.taam_partner_reservations('$RA', null, null, null, 'cancelled')")"
ok "  거름 없는 목록은 네 줄 그대로 · 파트너 함수 권한(비로그인 불가 · 회원 FORBIDDEN)은 그대로" "4/42501/42501" \
  "$(pt $SU "(select count(*) from jsonb_array_elements(r->'rows') e where e->>'pid' like 'OLD-pv%')" "public.taam_partner_reservations('$RA')")/$(st "$(ses anon rollback "select public.taam_partner_member('$RA', '$N_')")")/$(st "$(ses $T rollback "select public.taam_partner_member('$RA', '$N_')")")"
# 🆕 수정 5차 RULE-1 — 노쇼 + 방문일 뒤 반환은 방문이 아니다(종전엔 한 줄이 방문 1 · 노쇼 1 로 둘 다 셌다)
PVN="insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, visit_status, extra_data) values ('$N_','$RA','R_all','2026.10.01','cancelled','OLD-pvn', 1000, 'no_show', '{\"deposit_return\":{\"type\":\"returned\"},\"super_admin_processed_at\":\"2026-10-05T03:00:00Z\"}');"
ptn(){ val "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $PVN set local role authenticated; set local taam.uid = '$SU'; select $1 from (select $2 as r) s; rollback;" 2>&1)"; }
ok "[수정5 RULE-1] 파트너 팝업: 노쇼 + 반환 한 줄 → 방문 0 · 노쇼 1 · 줄 visit_counted 없음 · 「방문」 거름 0 · 「노쇼」 거름 1 · taam_visit_count 0" "0/1/none|0|1|0" \
  "$(ptn "(r->'stats'->>'visits') || '/' || (r->'stats'->>'no_shows') || '/' || coalesce((select coalesce(e->>'visit_counted', 'none') from jsonb_array_elements(r->'rows') e where e->>'pid' = 'OLD-pvn'), 'x')" "public.taam_partner_member('$RA', '$N_')")|$(ptn "(select count(*) from jsonb_array_elements(r->'rows') e where e->>'pid' = 'OLD-pvn')" "public.taam_partner_reservations('$RA', null, null, null, 'visited')")|$(ptn "(select count(*) from jsonb_array_elements(r->'rows') e where e->>'pid' = 'OLD-pvn')" "public.taam_partner_reservations('$RA', null, null, null, 'noshow')")|$(ptn "public.taam_visit_count('$N_', '$RA')" "1")"

PVC="insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, visit_status, extra_data) values ('$N_','$RA','R_all','2026.10.01','cancelled','OLD-pvc', 1000, 'cancelled', '{\"deposit_return\":{\"type\":\"returned\"},\"super_admin_processed_at\":\"2026-10-05T03:00:00Z\"}');"
ptc(){ val "$(psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $PVC set local role authenticated; set local taam.uid = '$SU'; select $1 from (select $2 as r) s; rollback;" 2>&1)"; }
ok "[수정6 RULE-1b] 파트너 팝업: 방문 취소 + 반환 한 줄 → 방문 0 · 취소 1 · 줄 visit_counted 없음 · 「방문」 거름 0 · 「취소」 거름 1 · taam_visit_count 0" "0/1/none|0|1|0" \
  "$(ptc "(r->'stats'->>'visits') || '/' || (r->'stats'->>'cancels') || '/' || coalesce((select coalesce(e->>'visit_counted', 'none') from jsonb_array_elements(r->'rows') e where e->>'pid' = 'OLD-pvc'), 'x')" "public.taam_partner_member('$RA', '$N_')")|$(ptc "(select count(*) from jsonb_array_elements(r->'rows') e where e->>'pid' = 'OLD-pvc')" "public.taam_partner_reservations('$RA', null, null, null, 'visited')")|$(ptc "(select count(*) from jsonb_array_elements(r->'rows') e where e->>'pid' = 'OLD-pvc')" "public.taam_partner_reservations('$RA', null, null, null, 'cancelled')")|$(ptc "public.taam_visit_count('$N_', '$RA')" "1")"

echo "── H-3. [수정2 RULE-3] 대관 게스트 시트(셰프가 보는 「御店 N回目」)의 방문 횟수 = 같은 셈"
KS="insert into public.tickets(user_id, restaurant_id, ticket_product_id, reservation_date, status, purchase_id, price, visit_status, extra_data) values
 ('$N_','$RA','R_all','2026.10.01','cancelled','OLD-ks1', 1000, null, '{\"deposit_return\":{\"type\":\"returned\"},\"super_admin_processed_at\":\"2026-10-05T03:00:00Z\"}'),
 ('$N_','$RA','R_all','2027.03.01','active','OLD-ks2', 1000, null, null),
 ('$T','$RA','R_all','2026.09.01','cancelled','OLD-ks3', 1000, null, '{\"deposit_return\":{\"type\":\"returned\",\"early\":true},\"super_admin_processed_at\":\"2026-08-20T03:00:00Z\"}'),
 ('$T','$RA','R_all','2027.03.01','active','OLD-ks4', 1000, null, null);
 insert into public.kashikiri_events(id, venue_id, ticket_product_id) values ('c0000000-0000-4000-8000-000000000001', '$RA', 'R_all');"
ks(){ psql $H -U postgres -d $DB -At -v VERBOSITY=verbose -c "begin; $KS set local taam.uid = '$SU'; select public.taam_kashikiri_import_teams('c0000000-0000-4000-8000-000000000001'); reset taam.uid; $1; rollback;" 2>&1 | tail -1; }
ok "[수정2 RULE-3] 구매자 불러오기: 방문 후 반환 1건 손님 = 1回目(종전 初訪問 0) · 조기 반환 손님 = 0 · 공개 대상 조건이 쓰는 셈과 같다" "1/0/1" \
  "$(ks "select (select g.visit_count from public.kashikiri_guests g join public.kashikiri_teams t on t.id = g.team_id where t.ticket_id = (select id::text from public.tickets where purchase_id = 'OLD-ks2')) || '/' || (select g.visit_count from public.kashikiri_guests g join public.kashikiri_teams t on t.id = g.team_id where t.ticket_id = (select id::text from public.tickets where purchase_id = 'OLD-ks4')) || '/' || public._taam_visit_count_raw('$N_', '$RA')")"
ok "[수정2 RULE-3] 바꾼 곳은 방문 셈 한 곳 — 함수 권한(슈퍼어드민만) · 표시(TICKET_HIDE_20261120) 그대로" "42501/t" \
  "$(st "$(psql $H -U taam_t_authn -d $DB -At -v VERBOSITY=verbose -c "begin; set local role authenticated; set local taam.uid = '$T'; select public.taam_kashikiri_import_teams(gen_random_uuid()); rollback;" 2>&1)")/$(q "select (prosrc like '%TICKET_HIDE_20261120%' and prosrc like '%_taam_visit_count_raw(r.user_id, e.venue_id::text)%' and prosrc not like '%t2.visit_status%')::text::char(1) from pg_proc where oid = 'public.taam_kashikiri_import_teams(uuid)'::regprocedure")"

echo "── I. 확인 표 · 개인 자료"
# 🆕 수정 5차 SRV-2 — 다시 돌리면 승인 대기 회차의 명단 표 줄(수정 3차 전 · SQL Editor 로 넣은 것)을 대기 명단으로 옮긴다(옛 두 줄이면 차단이 이긴다)
$PG -c "insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_pend','$M','allow'), ('R_pend','$T','allow'), ('R_pend','$T','block')" >/dev/null
ok "세 번째 실행(자료가 쌓인 뒤) — 성공 · ❌ 0 · ⚠ 0 · ✅ 18줄 + 정보 7줄 ([수정2] ③-b 패키지 입구 · ⑱ 게스트 시트 · [수정3] ⑲ 승인 대기 회차 명단 · [수정5] ⑳ 대기 명단 · ㉑ 대기 줄 수)" "0/0/0/18/25" "$(mig $OUT/run3.txt)/$(grep -c '❌' $OUT/run3.txt)/$(grep -c '⚠' $OUT/run3.txt)/$(grep -c '✅' $OUT/run3.txt)/$(grep -c -E '^ (①|②|③|④|⑤|⑥|⑦|⑧|⑨|⑩|⑪|⑫|⑬|⑭|⑮|⑯|⑰|⑱|⑲|⑳|㉑)' $OUT/run3.txt)"
ok "[수정3 S1] 확인 표 ⑲ — 승인 대기 회차에 명단 줄이 없으면 0" "0" "$(grep '⑲' $OUT/run3.txt | sed -E 's/.*\| *//')"
ok "[수정5 SRV-2] 세 번째 실행이 R_pend 의 명단 표 줄 셋을 대기 명단 두 줄로(M 전용 · T 차단) 옮겼다 · 확인 표 ㉑ = 2 · 알림 줄 1" "0/M:allow,T:block/2/1" \
  "$(q "select count(*) from public.ticket_access_lists where ticket_id = 'R_pend'")/$(q "select string_agg(case user_id when '$M' then 'M' when '$T' then 'T' end || ':' || access_type, ',' order by access_type, user_id) from public.ticket_access_staged where ticket_id = 'R_pend'")/$(grep '㉑' $OUT/run3.txt | sed -E 's/.*\| *//')/$(grep -c '대기 명단으로 옮겼다' $OUT/run3.txt)"
$PG -c "delete from public.ticket_access_staged where ticket_id = 'R_pend'" >/dev/null
ok "정보 줄 — 차단·전용·활성 제한·조건 회차·살아 있는 패키지 수가 표의 실제 값" "$(q "select (select count(*) from public.ticket_access_lists where access_type='block') || '/' || (select count(*) from public.ticket_access_lists where access_type='allow') || '/' || (select count(*) from public.member_bans where until is null or until >= (now() at time zone 'Asia/Seoul')::date) || '/' || (select count(*) from public.ticket_products where audience->>'mode' = 'conditions') || '/' || (select count(*) from public.ticket_packages where status = 'active')")" \
  "$(grep '⑫' $OUT/run3.txt | sed -E 's/.*\| *//')/$(grep '⑬' $OUT/run3.txt | sed -E 's/.*\| *//')/$(grep '⑭' $OUT/run3.txt | sed -E 's/.*\| *//')/$(grep '⑮' $OUT/run3.txt | sed -E 's/.*\| *//')/$(grep '⑯' $OUT/run3.txt | sed -E 's/.*\| *//')"
ok "실행 출력 어디에도 이름·전화·이메일·사유·uid 가 없다(공개 로그)" "0" "$(cat $OUT/run1.txt $OUT/run2.txt $OUT/run3.txt $OUT/unk.txt | grep -c -E '이름-|010-9000|th\.example|사유-비밀|a0000000-0000-4000')"
ok "설치 뒤에도 자료는 그대로(명단·제한·기록 건수가 실행 전후 같다)" "t" "$([ "$(q "select (select count(*) from public.ticket_access_lists) || '/' || (select count(*) from public.member_bans) || '/' || (select count(*) from public.ticket_hide_log)")" = "$(mig $OUT/run4.txt >/dev/null; q "select (select count(*) from public.ticket_access_lists) || '/' || (select count(*) from public.member_bans) || '/' || (select count(*) from public.ticket_hide_log)")" ] && echo t)"
# 확인 표만 떼어 — 일부러 깨뜨린 설치에서 ❌ 가 나오는가
sed -n '/^with fn_rule(sig) as (values/,$p' $MIG > $OUT/check.sql
chk(){ psql -h /tmp -X -U postgres -d $DB -At -c "begin; $1" -f $OUT/check.sql -c "rollback;" 2>&1; }
ok "확인 표만 다시 — 멀쩡한 설치는 ❌ 0" "0" "$(chk "" | grep -c '❌')"
ok "깨진 설치: 가드 트리거를 지우면 ③ 이 ❌" "1" "$(chk "drop trigger trg_taam_guard_ticket_seeable on public.tickets;" | grep '③' | grep -c '❌')"
ok "깨진 설치: 가드를 꺼 두면(disable) ③ 이 ❌" "1" "$(chk "alter table public.tickets disable trigger trg_taam_guard_ticket_seeable;" | grep '③' | grep -c '❌')"
ok "깨진 설치: 규칙 함수를 회원에게 열면 ④-a 가 ❌(이름을 말한다)" "1" "$(chk "grant execute on function public._taam_ticket_rule_why(text, uuid, boolean) to authenticated;" | grep '④-a' | grep -c '❌ public._taam_ticket_rule_why')"
ok "깨진 설치: 옛 정책이 남으면 ⑤ 가 ❌ · 회원에게 쓰기 권한이 생기면 ⑥ 이 ❌ · note 칸을 열면 ⑥ 이 ❌" "1/1/1" "$(chk "create policy mb_read on public.member_bans for select to authenticated using (user_id = auth.uid());" | grep '⑤' | grep -c '❌')/$(chk "grant insert on public.member_bans to authenticated;" | grep '⑥' | grep -c '❌')/$(chk "grant select (note) on public.ticket_access_lists to authenticated;" | grep '⑥' | grep -c '❌')"
ok "[수정1] 깨진 설치: 가드를 INSERT 만으로 다시 걸면 ③ 이 ❌ · 방문 횟수를 비로그인에게 열면 ④-d 가 ❌(이름을 말한다) · 파트너 함수가 옛 판이면 ⑰ 이 ⚠(❌ 아님)" "1/1/1/0" "$(chk "drop trigger trg_taam_guard_ticket_seeable on public.tickets; create trigger trg_taam_guard_ticket_seeable before insert on public.tickets for each row execute function public.taam_guard_ticket_seeable();" | grep '③' | grep -c '❌')/$(chk "grant execute on function public.taam_visit_count(uuid, text) to anon;" | grep '④-d' | grep -c '❌ public.taam_visit_count')/$(chk "$(cat $FX/taam_partner_member.sql)" | grep '⑰' | grep -c '⚠')/$(chk "$(cat $FX/taam_partner_member.sql)" | grep -c '❌')"
ok "깨진 설치: 관리 RPC 를 비로그인에게 열면 ④-b 가 ❌ · 기록 트리거를 지우면 ⑦ 이 ❌" "1/1" "$(chk "grant execute on function public.taam_member_bans_list() to anon;" | grep '④-b' | grep -c '❌')/$(chk "drop trigger trg_taam_tal_log on public.ticket_access_lists;" | grep '⑦' | grep -c '❌')"
ok "[수정2] 깨진 설치: 패키지 입구 가드 하나를 지우거나 끄면 ③-b 가 ❌ · 게스트 시트 함수가 옛 판이면 ⑱ 이 ⚠(❌ 아님)" "1/1/1/0" "$(chk "drop trigger trg_taam_guard_pkg_group_seeable on public.ticket_package_orders;" | grep '③-b' | grep -c '❌')/$(chk "alter table public.payment_orders disable trigger trg_taam_guard_pkg_topup_seeable;" | grep '③-b' | grep -c '❌')/$(chk "$(cat $FX/taam_kashikiri_import_teams.sql)" | grep '⑱' | grep -c '⚠')/$(chk "$(cat $FX/taam_kashikiri_import_teams.sql)" | grep -c '❌')"
ok "[수정3 S1] 깨진 설치: 승인 대기 회차에 명단 줄이 남아 있으면(SQL Editor 로 넣음 · 승인 뒤 다시 대기로) ⑲ 가 ⚠ 로 줄 수를 말한다(❌ 아님)" "1/0" "$(chk "insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_pend','$M','allow'), ('R_pend','$T','block');" | grep '⑲' | grep -c '⚠ 2줄')/$(chk "insert into public.ticket_access_lists(ticket_id, user_id, access_type) values ('R_pend','$M','allow');" | grep -c '❌')"
ok "[수정5 SRV-2] 깨진 설치: 대기 명단을 회원에게 열거나(권한) 정책을 만들거나 승인 때 옮기는 트리거를 지우면 ⑳ 이 ❌" "1/1/1/1" "$(chk "grant select on public.ticket_access_staged to authenticated;" | grep '⑳' | grep -c '❌')/$(chk "create policy x on public.ticket_access_staged for select to authenticated using (true);" | grep '⑳' | grep -c '❌')/$(chk "drop trigger trg_taam_tp_staged_access on public.ticket_products;" | grep '⑳' | grep -c '❌')/$(chk "alter table public.ticket_products disable trigger trg_taam_tp_staged_access_del;" | grep '⑳' | grep -c '❌')"
ok "taam_visit_count 가 옛 판(라이브 원문)으로 돌아가면 ⑨ 가 ⚠(❌ 아님)" "1/0" "$(chk "$(cat $FX/taam_visit_count.sql)" | grep '⑨' | grep -c '⚠ taam_visit_count')/$(chk "$(cat $FX/taam_visit_count.sql)" | grep -c '❌')"
ok "방문 판정 원본이 바뀌면 ⑨ 가 ⚠(❌ 아님)" "1/0" "$(chk "create or replace function public.taam_visit_tier(p_user uuid, p_restaurant text) returns text language sql stable as \$f\$ select 'first'::text \$f\$;" | grep '⑨' | grep -c '⚠')/$(chk "create or replace function public.taam_visit_tier(p_user uuid, p_restaurant text) returns text language sql stable as \$f\$ select 'first'::text \$f\$;" | grep -c '❌')"

rm -rf "$OUT"
# 이 스크립트가 만든 DB 셋을 지운다(TH_KEEP=1 이면 남긴다 — 실패를 손으로 볼 때)
if [ -z "${TH_KEEP:-}" ]; then for d in $DB $DBU $DBB ${DB}_pkg; do psql $H -U postgres -d postgres -c "drop database if exists $d" >/dev/null 2>&1; done; fi
echo
if [ $FAIL = 0 ]; then echo "ALL OK ($N)"; else echo "FAILED $FAIL / $N"; fi
exit $FAIL
