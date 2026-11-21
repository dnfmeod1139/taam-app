-- 라이브 pg_get_functiondef 원문 2026-11-21 읽기 전용 · md5(prosrc) d86ee6b4ec8ac7ccd5d308d2e60e6c65 (수정 2차 — 대관 게스트 시트 방문 횟수)
CREATE OR REPLACE FUNCTION public.taam_kashikiri_import_teams(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  e        public.kashikiri_events%rowtype;
  r        record;
  v_seq    int;
  v_made   int := 0;
  v_skip   int := 0;
  v_label  text;
  v_team   uuid;
  v_visits int;
begin
  if not is_super_admin(auth.uid()) then
    raise exception '권한이 없습니다' using errcode = '42501';
  end if;

  select * into e from public.kashikiri_events where id = p_event_id;
  if not found then raise exception '회차를 찾을 수 없습니다' using errcode = 'P0002'; end if;
  if coalesce(e.ticket_product_id, '') = '' then
    raise exception '이 회차에 연결된 판매 티켓이 없습니다' using errcode = '22023';
  end if;

  select coalesce(max(seq), 0) into v_seq
    from public.kashikiri_teams where event_id = e.id;

  for r in
    select t.id, t.user_id, t.party_size, t.buyer_name
      from public.tickets t
     where t.ticket_product_id = e.ticket_product_id
       and coalesce(t.status, '') = 'active'
     order by t.created_at
  loop
    -- 이미 불러온 구매는 건너뛴다
    if exists (select 1 from public.kashikiri_teams kt
                where kt.event_id = e.id and kt.ticket_id = r.id::text) then
      v_skip := v_skip + 1;
      continue;
    end if;

    -- 게스트 시트는 姓 + 様 만 적는다. 한글 이름이라 그대로는 셰프가 못 읽으므로
    -- 첫 글자만 남긴다. 어드민이 조 수정에서 손볼 수 있는 초안이다.
    v_label := nullif(trim(coalesce(r.buyer_name, '')), '');
    v_label := case when v_label is null then '게스트'
                    else substr(v_label, 1, 1) || '様' end;

    -- 그 매장 방문 횟수 — taam_visit_count 를 부르지 않는다.
    --   그 함수는 호출자 권한을 따로 보므로 여기서 예외가 날 수 있다.
    --   같은 규칙을 그대로 센다 (attended · 취소 제외).
    select count(*) into v_visits
      from public.tickets t2
     where t2.user_id = r.user_id
       and t2.restaurant_id = e.venue_id
       and t2.visit_status = 'attended'
       and coalesce(t2.status, '') not in ('cancelled', 'canceled');

    v_seq := v_seq + 1;
    insert into public.kashikiri_teams
      (event_id, seq, host_user_id, host_label, pax, ticket_id)
    values
      (e.id, v_seq, r.user_id, v_label, greatest(1, coalesce(r.party_size, 1)), r.id::text)
    returning id into v_team;

    insert into public.kashikiri_guests
      (team_id, seq, display_name, user_id, is_host, visit_count)
    values
      (v_team, 1, v_label, r.user_id, true, coalesce(v_visits, 0));

    v_made := v_made + 1;
  end loop;

  -- 총 인원은 조 합계로 다시 맞춘다 (손으로 적어 둔 값이 어긋나 있을 수 있다)
  update public.kashikiri_events
     set total_pax = coalesce((select sum(pax) from public.kashikiri_teams where event_id = e.id), 0),
         updated_at = now()
   where id = e.id;

  return jsonb_build_object('created', v_made, 'skipped', v_skip,
    'total_pax', (select coalesce(sum(pax),0) from public.kashikiri_teams where event_id = e.id));
end;
$function$
