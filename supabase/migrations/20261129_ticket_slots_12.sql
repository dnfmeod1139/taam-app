-- ════════════════════════════════════════════════════════════════════
-- 2026-11-29 고정 인원석 1~12인석
--
-- 운영 요청: 「고정 구성에 1인석부터 12인석까지 — 그중 하나를 고를 수 있게」.
-- 종전 고정 구성은 1·2·4인석(slots s1/s2/s4)만 있었고 서버도 그 셋만 셌다.
--
--   A. taam_ticket_sold_slots — 인원별 판매 수를 s1 … s12 로 (종전 s1·s2·s4 + total 은 그대로)
--      toss-order·앱이 slots['s'+인원] / sold['s'+인원] 으로 읽으므로 새 칸만 더하면 된다.
--   B. enforce_ticket_capacity ②-B 고정 슬롯 — 1~12인석 개수 한도
--      · 그 인원석이 있으면: 판매 수가 개수에 닿으면 SLOT_SOLD_OUT (종전과 같은 규칙 · 인원만 넓힘)
--      · 그 인원석이 없으면: 회원 결제 행(PAY*)은 언제나 INVALID_PARTY_SIZE (종전엔 3·5인 등이 그냥 지났다 —
--        2인석만 있는 회차에 REST 로 3인 홀드를 넣을 수 있었다) · 운영 행(초대·수동·결제 링크)은 종전대로
--        1·2·4인일 때만 거절 (어드민 판단 채널을 새로 막지 않는다)
--      라이브 본문 md5 가 20260929_kashikiri_seat_sync3.sql 판(dc48e187…)일 때만 ②-B 블록을 바꿔 다시 만든다.
--      이미 새 판(SLOTS12_20261129)이면 ✅ · 모르는 판이면 건너뛰고 ❌.
--   배포 전 라이브: 새 칸(s3·s5…)을 쓰는 회차 0 · 고정 회차에 1·2·4 가 아닌 회원 결제 행 0.
-- ════════════════════════════════════════════════════════════════════

-- 슬롯 칸 읽기 — 숫자가 아니면 0 (종전 ::int 는 '2.0' 같은 값에 터졌다)
create or replace function public._taam_slot_n(p_slots jsonb, p_n integer)
returns integer
language sql
immutable
as $fn$
  select case
           when p_slots is null or p_n is null or p_n < 1 then 0
           when coalesce(p_slots->>('s' || p_n), '') ~ '^\s*\d{1,6}\s*$' then (p_slots->>('s' || p_n))::int
           else 0
         end
$fn$;

-- A. 판매 수
create or replace function public.taam_ticket_sold_slots(p_ticket_id text)
returns json
language sql
stable security definer
set search_path to 'public'
as $function$
  select json_build_object(
    'total', coalesce(sum(party_size), 0)::int,
    's1',  count(*) filter (where party_size = 1)::int,
    's2',  count(*) filter (where party_size = 2)::int,
    's3',  count(*) filter (where party_size = 3)::int,
    's4',  count(*) filter (where party_size = 4)::int,
    's5',  count(*) filter (where party_size = 5)::int,
    's6',  count(*) filter (where party_size = 6)::int,
    's7',  count(*) filter (where party_size = 7)::int,
    's8',  count(*) filter (where party_size = 8)::int,
    's9',  count(*) filter (where party_size = 9)::int,
    's10', count(*) filter (where party_size = 10)::int,
    's11', count(*) filter (where party_size = 11)::int,
    's12', count(*) filter (where party_size = 12)::int
  )
    from public.tickets
   where ticket_product_id = p_ticket_id
     and coalesce(status, '') <> 'cancelled';
$function$;

-- B. 정원 트리거 ②-B
do $mig$
declare
  v_src   text;
  v_md5   text;
  v_i     integer;
  v_new   text;
  v_block constant text := $blk$  -- ②-B 고정 슬롯(1~12인석 · SLOTS12_20261129)
  --   그 인원석이 있으면 개수 한도. 없으면 회원 결제 행(PAY*)은 언제나 거절, 운영 행은 종전대로 1·2·4인만 거절.
  v_has_slot := false;
  for v_g in 1..12 loop
    if public._taam_slot_n(v_slots, v_g) > 0 then v_has_slot := true; exit; end if;
  end loop;
  if v_has_slot and coalesce(new.party_size, 0) > 0 then
    v_slot_cap := public._taam_slot_n(v_slots, new.party_size);
    if v_slot_cap <= 0 then
      if coalesce(new.party_size, 0) in (1, 2, 4) or coalesce(new.purchase_id, '') ~ '^PAY' then
        raise exception 'INVALID_PARTY_SIZE: 이 티켓에는 %인석이 없습니다', new.party_size
          using errcode = 'P0001';
      end if;
    else
      select count(*) into v_sold_cnt
        from public.tickets
       where ticket_product_id = new.ticket_product_id
         and party_size = new.party_size
         and coalesce(status, '') <> 'cancelled';
      if v_sold_cnt >= v_slot_cap then
        raise exception 'SLOT_SOLD_OUT: %인석 %개 모두 판매됨', new.party_size, v_slot_cap
          using errcode = 'P0001';
      end if;
    end if;
  end if;

  return new;
end;
$blk$;
begin
  select p.prosrc, md5(p.prosrc) into v_src, v_md5
    from pg_proc p where p.oid = to_regproc('public.enforce_ticket_capacity');
  if v_src is null then
    raise warning '❌ enforce_ticket_capacity 가 없다 — 건너뜀';
    return;
  end if;
  if v_src like '%SLOTS12_20261129%' then
    raise notice '[slots12] 이미 새 판';
    return;
  end if;
  if v_md5 <> 'dc48e1872ca0806ddd17bba7f02636e1' then
    raise warning '❌ enforce_ticket_capacity 라이브 본문이 저장소 판과 다르다(md5 %) — 건너뜀', v_md5;
    return;
  end if;
  v_i := strpos(v_src, '  -- ②-B 고정 슬롯(1·2·4인석)');
  if v_i = 0 then
    raise warning '❌ ②-B 블록을 못 찾았다 — 건너뜀';
    return;
  end if;
  v_new := left(v_src, v_i - 1) || v_block;
  -- 루프 변수 선언(declare 끝에 한 줄)
  v_new := replace(v_new, E'  v_next_solo integer;\n', E'  v_next_solo integer;\n  v_g         integer;\n');
  execute format('create or replace function public.enforce_ticket_capacity() returns trigger language plpgsql security definer set search_path to %L as %L', 'public', v_new);
  raise notice '[slots12] 정원 트리거 교체';
end $mig$;

-- ── 확인 (한 표) — ❌ 가 한 줄도 없어야 정상 ──
select '① 판매 수 함수가 s1~s12 를 준다' as what,
       case when (select prosrc from pg_proc where oid = to_regproc('public.taam_ticket_sold_slots')) like '%''s12''%' then '✅' else '❌' end as result
union all
select '② 정원 트리거 1~12인석 판(SLOTS12_20261129)',
       case when exists (select 1 from pg_proc where oid = to_regproc('public.enforce_ticket_capacity') and prosrc like '%SLOTS12_20261129%')
            then '✅' else '❌ 바뀌지 않음 — 알림 메시지 확인' end
union all
select '③ 트리거 trg_enforce_ticket_capacity 켜짐',
       case when exists (select 1 from pg_trigger where tgname = 'trg_enforce_ticket_capacity' and tgrelid = 'public.tickets'::regclass and tgenabled = 'O')
            then '✅' else '❌' end
union all
select '④ 1·2·4 외 인원석을 쓰는 고정 회차(정보)',
       (select count(*)::text from public.ticket_products
         where coalesce(slots->>'mode', '') <> 'flex'
           and (select bool_or(public._taam_slot_n(slots::jsonb, g) > 0) from generate_series(1, 12) g where g not in (1, 2, 4)));
