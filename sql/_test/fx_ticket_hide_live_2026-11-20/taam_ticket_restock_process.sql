CREATE OR REPLACE FUNCTION public.taam_ticket_restock_process(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  ev record; chk jsonb; v_rows jsonb := '[]'::jsonb; v_n int := 0;
  v_title text; v_body text; v_url text; v_tier text; v_members uuid[]; v_admins uuid[]; v_made int;
  v_role text := coalesce(current_setting('request.jwt.claims', true)::jsonb->>'role', '');
begin
  if not (public._taam_uid_is_super() or v_role = 'service_role' or session_user = 'postgres') then
    raise exception '권한이 없습니다' using errcode = '42501';
  end if;
  for ev in select * from public.ticket_restock_events where status = 'pending' order by created_at limit p_limit for update skip locked loop
    v_n := v_n + 1;
    chk := public.taam_ticket_restock_check(ev.ticket_product_id);
    if not coalesce((chk->>'ok')::boolean, false) then
      update public.ticket_restock_events set status = 'skipped', reason = chk->>'reason', processed_at = now() where id = ev.id;
      continue;
    end if;
    v_tier  := coalesce(chk->>'min_tier', '');
    v_title := '🎫 취소표가 나왔습니다';
    v_body  := coalesce(nullif(chk->>'rest',''), '매장') || ' · ' || (chk->>'date')
             || case when coalesce(chk->>'time','') <> '' then ' ' || (chk->>'time') else '' end
             || ' · 잔여 ' || (chk->>'seats_left') || '석 — 지금 예약할 수 있어요';
    v_url   := '/?ticket=' || ev.ticket_product_id;

    -- 받을 회원: 살 수 있는 사람만
    select coalesce(array_agg(p.id), '{}') into v_members
      from public.profiles p
     where p.deleted_at is null
       and coalesce(p.role, '') not in ('superadmin', 'super_admin')
       and (p.notif_prefs -> 'restock') is distinct from 'false'::jsonb
       and (p.notif_prefs -> 'all') is distinct from 'false'::jsonb
       and ( public.taam_tier_is_open(v_tier)
             or (v_tier = '' and upper(coalesce(p.membership_tier, '')) <> 'A')
             or public.taam_tier_rank(public.taam_user_tier(p.id)) >= public.taam_tier_rank(v_tier) )
       and public.taam_ticket_visible(ev.ticket_product_id, p.id)
       and not exists (select 1 from public.tickets t
                        where t.user_id = p.id and t.ticket_product_id = ev.ticket_product_id
                          and coalesce(t.status, '') <> 'cancelled');
    select coalesce(array_agg(p.id), '{}') into v_admins
      from public.profiles p where p.deleted_at is null and coalesce(p.role, '') in ('superadmin', 'super_admin');

    with ins as (
      insert into public.notifications (user_id, type, title, body, url, payload)
      select u, 'ticket_restock', v_title, v_body, v_url,
             jsonb_build_object('kind', 'ticket_restock', 'ticket_id', ev.ticket_product_id, 'event_id', ev.id,
                                'rest', chk->>'rest', 'date', chk->>'date', 'time', chk->>'time',
                                'seats_left', (chk->>'seats_left')::int)
        from unnest(v_members || v_admins) as u
      returning id)
    select count(*) into v_made from ins;

    update public.ticket_restock_events set status = 'sent', made = v_made, processed_at = now(), reason = null where id = ev.id;
    v_rows := v_rows || jsonb_build_object('event_id', ev.id, 'ticket_id', ev.ticket_product_id,
                                           'title', v_title, 'body', v_body, 'url', v_url,
                                           'rest', chk->>'rest', 'date', chk->>'date', 'time', chk->>'time',
                                           'seats_left', (chk->>'seats_left')::int,
                                           'member_ids', to_jsonb(v_members), 'admin_ids', to_jsonb(v_admins));
  end loop;
  return jsonb_build_object('events', v_n, 'rows', v_rows);
end $function$;
