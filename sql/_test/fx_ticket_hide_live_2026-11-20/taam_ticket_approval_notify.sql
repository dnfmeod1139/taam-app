CREATE OR REPLACE FUNCTION public.taam_ticket_approval_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_rest text; v_when text; v_partner boolean; v_n int;
begin
  begin
    v_partner := auth.uid() is not null and not public.is_super_admin(auth.uid()) and pg_trigger_depth() <= 1;
    select name into v_rest from public.restaurants where id::text = NEW.rest_id::text;
    v_rest := coalesce(v_rest, NEW.rest_name, '매장');
    v_when := coalesce(NEW.date, '') || ' ' || coalesce(NEW.time, '');
    if v_partner and TG_OP = 'INSERT' and coalesce(NEW.status, '') = 'pending' then
      if to_regprocedure('public.taam_rate_hit(text, integer, interval)') is not null
         and not public.taam_rate_hit('tp_approval_notify:' || auth.uid()::text, 30, interval '1 hour') then
        return NEW;   -- 알림만 건너뛴다 · 업로드 자체는 그대로
      end if;
      insert into public.notifications (user_id, type, title, body, url, payload)
      select p.id, 'ticket_upload_request', '티켓 업로드 신청', v_rest || ' · ' || v_when, '/',
             jsonb_build_object('ticket_id', NEW.id::text, 'rest_id', NEW.rest_id::text, 'edit', false, 'via', 'trg_taam_ticket_approval_notify')
        from public.profiles p where p.role in ('superadmin', 'super_admin');
      get diagnostics v_n = row_count;
      if v_n > 0 and to_regprocedure('public.taam_admin_push(text, text, text, text, text)') is not null then
        begin perform public.taam_admin_push('티켓 업로드 신청', v_rest || ' · ' || v_when, '/', 'tpup-' || NEW.id::text, 'admin'); exception when others then null; end;
      end if;
    elsif TG_OP = 'UPDATE' and coalesce(OLD.status, '') = 'pending' and coalesce(NEW.status, '') in ('active', 'soldout') then
      -- 정원이 이미 찬 회차는 BEFORE 재계산이 soldout 으로 바꾼다 — 그래도 승인이다(2차 리뷰)
      insert into public.notifications (user_id, type, title, body, url, payload)
      select g.user_id, 'ticket_approved', '티켓이 승인되었습니다', v_rest || ' · ' || v_when || ' — 회원에게 공개됐습니다', '/', jsonb_build_object('ticket_id', NEW.id::text, 'rest_id', NEW.rest_id::text)
        from public.admin_grants g where g.status = 'approved' and (g.rest_id = NEW.rest_id::text or g.venue_id = NEW.rest_id::text);
    end if;
  exception when others then null;
  end;
  return NEW;
end $function$
;
