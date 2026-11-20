CREATE OR REPLACE FUNCTION public.enforce_ticket_approval()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_diff jsonb; v_keep jsonb; v_old jsonb; v_merged jsonb; v_rest text;
begin
  -- ① 중첩 갱신(tickets 트리거의 매진 동기화 · 서버 함수) — **어느 세션이든** 승인 대기 회차의 status 는 지킨다(승인은 depth 1 의 직접 UPDATE 로만)
  if TG_OP = 'UPDATE' and pg_trigger_depth() > 1 and coalesce(OLD.status, '') = 'pending' and coalesce(NEW.status, '') <> 'pending' then
    NEW.status := 'pending';
  end if;
  -- 슈퍼어드민: 전부 허용 · 승인(pending→active/soldout) 때 도장
  if public.is_super_admin(auth.uid()) then
    if TG_OP = 'UPDATE' and coalesce(OLD.status, '') = 'pending' and coalesce(NEW.status, '') in ('active', 'soldout') then
      NEW.approved_by := auth.uid(); NEW.approved_at := now();
    end if;
    return NEW;
  end if;
  -- 서버(auth.uid() null — SQL Editor · service_role) · 중첩 갱신은 그대로
  if auth.uid() is null or pg_trigger_depth() > 1 then return NEW; end if;

  if TG_OP = 'INSERT' then
    -- 앱 저장은 PostgREST upsert(INSERT … ON CONFLICT DO UPDATE)라 있는 행에도 BEFORE INSERT 가 먼저 돈다 — 그때는 UPDATE 가지가 판정한다
    if exists (select 1 from public.ticket_products x where x.id::text = NEW.id::text) then return NEW; end if;
    if coalesce(NEW.status, '') <> 'pending' then
      raise exception 'ADMIN_MUST_UPLOAD_PENDING' using errcode = 'P0001';
    end if;
    if NEW.rest_id is null or not public.taam_rest_admin_ok(NEW.rest_id::text) then
      raise exception 'NOT_YOUR_RESTAURANT' using errcode = 'P0001';
    end if;
    NEW.approved_by := null; NEW.approved_at := null; NEW.review_note := null;
    NEW.repurchase_open := false;
    -- 게스트석(guest_*)·재구매 해제 시각·공개 대상은 슈퍼어드민 RPC 몫 — UPDATE 에선 되돌리고 INSERT 에선 기본값으로(있는 칸만 · 5차 리뷰: 업로드로 「게스트석 열림 · ₩1 · 슈퍼어드민이 열었음」을 넣던 길)
    NEW := jsonb_populate_record(NEW, (select coalesce(jsonb_object_agg(x.k, x.d), '{}'::jsonb)
             from (values ('guest_open', 'false'::jsonb), ('guest_open_reason', 'null'::jsonb), ('guest_price', 'null'::jsonb), ('guest_seat_qty', '0'::jsonb),
                          ('guest_opened_at', 'null'::jsonb), ('guest_opened_by', 'null'::jsonb), ('repurchase_open_at', 'null'::jsonb), ('audience', 'null'::jsonb)) x(k, d)
            where to_jsonb(NEW) ? x.k));
    perform public._taam_tp_check_input(to_jsonb(NEW), null);
    NEW.updated_at := now();   -- 파트너 쓰기의 시각은 서버가 적는다(게시 승인 직전 「그 사이 바뀌었나」 대조의 근거 · 4차 리뷰)
    return NEW;
  end if;

  -- UPDATE
  if NEW.rest_id::text is distinct from OLD.rest_id::text then
    raise exception 'NOT_YOUR_RESTAURANT' using errcode = 'P0001';
  end if;
  if not public.taam_rest_admin_ok(OLD.rest_id::text) then
    raise exception 'NOT_YOUR_RESTAURANT' using errcode = 'P0001';
  end if;
  if coalesce(OLD.status, '') = 'pending' and coalesce(NEW.status, '') = 'active' then
    raise exception 'ONLY_SUPERADMIN_APPROVES' using errcode = 'P0001';
  end if;
  -- 파트너가 못 만지는 칸(도장 · 검토 메모 · 재구매 해제 · 공개 대상 · 업로더 · 매장 이름 · 판매 오픈) — 예외 없이 OLD 로 되돌린다(있는 칸만)
  v_old := to_jsonb(OLD);
  select jsonb_object_agg(k, v_old -> k) into v_keep from unnest(public._taam_tp_revert_cols()) k where v_old ? k;
  if v_keep is not null then NEW := jsonb_populate_record(NEW, v_keep); end if;
  perform public._taam_tp_check_input(to_jsonb(NEW), v_old);
  NEW.updated_at := now();   -- 파트너가 옛 updated_at 을 보내 「그 사이 바뀌었나」 대조를 비켜 가던 길(4차 리뷰)

  if coalesce(OLD.status, '') = 'pending' then
    -- 승인 전 회차는 내용을 바로 고친다(어차피 승인 대상) · 상태는 못 바꾼다
    if coalesce(NEW.status, '') <> 'pending' then
      raise exception 'BAD_STATUS_CHANGE: 승인 대기 회차의 상태는 슈퍼어드민이 정합니다' using errcode = 'P0001';
    end if;
    return NEW;
  end if;

  -- 승인된(또는 그 밖의 어떤 status 든) 회차 — 옛 앱(2026.10.28-a 이전)은 수정 저장에 'pending' 을 보낸다: 「상태 변경 없음」으로 읽는다
  if coalesce(NEW.status, '') = 'pending' then NEW.status := OLD.status; end if;
  if coalesce(OLD.status, '') in ('active', 'soldout', 'deleteRequest') then
    if coalesce(NEW.status, '') not in ('active', 'soldout', 'deleteRequest') then
      raise exception 'BAD_STATUS_CHANGE: 파트너는 매진/판매중/삭제 신청만 바꿀 수 있습니다' using errcode = 'P0001';
    end if;
  elsif NEW.status is distinct from OLD.status then
    -- 슈퍼어드민이 숨겨 둔(hidden 등) 회차의 상태는 파트너가 못 바꾼다 — 모르는 상태 = 자유가 아니다(2차 리뷰)
    raise exception 'BAD_STATUS_CHANGE: 이 회차의 상태는 슈퍼어드민이 정합니다' using errcode = 'P0001';
  end if;
  -- 내용이 바뀌었으면 **되돌리고 큐에 적는다** — 승인(taam_ticket_edit_review)이 반영한다
  v_diff := public._taam_tp_content_diff(v_old, to_jsonb(NEW));
  if v_diff <> '{}'::jsonb then
    select jsonb_object_agg(k, v_old -> k) into v_keep from jsonb_object_keys(v_diff) k;
    -- 설명이 큐로 가면 그 저장이 같이 찍은 번역 상태(i18n_status_* = 'pending')도 되돌린다 — 옛 설명을 번역하게 두지 않는다 · 승인 때 다시 pending(3차 리뷰)
    if v_diff ? 'ticket_desc' then
      v_keep := v_keep || coalesce((select jsonb_object_agg(k, v_old -> k) from unnest(array['i18n_status_en', 'i18n_status_jp', 'i18n_status_ja']) k where v_old ? k), '{}'::jsonb);
    end if;
    NEW := jsonb_populate_record(NEW, v_keep);
    select coalesce(e.edit, '{}'::jsonb) || v_diff into v_merged from public.ticket_product_edits e where e.ticket_id = NEW.id::text;
    v_merged := coalesce(v_merged, v_diff);
    if not public._taam_tp_edit_ok(v_merged) then
      raise exception 'EDIT_TOO_LONG: 수정 내용이 너무 큽니다(글자 2,000자 · 전체 16KB)' using errcode = 'P0001';
    end if;
    insert into public.ticket_product_edits (ticket_id, rest_id, edit, requested_by, requested_at, updated_at)
    values (NEW.id::text, NEW.rest_id::text, v_merged, auth.uid(), now(), now())
    on conflict (ticket_id) do update set edit = excluded.edit, requested_by = excluded.requested_by, updated_at = now();
    perform public._taam_tp_edit_notify(NEW.id::text, NEW.rest_id::text, NEW.rest_name, coalesce(NEW.date, '') || ' ' || coalesce(NEW.time, ''), auth.uid());
  end if;
  return NEW;
end;
$function$
;
