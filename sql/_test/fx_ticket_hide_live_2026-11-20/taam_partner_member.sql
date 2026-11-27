CREATE OR REPLACE FUNCTION public.taam_partner_member(p_rest text, p_uid uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_p record; v_rows jsonb; v_inv jsonb; v_related boolean;
begin
  if not (public._taam_uid_is_super() or public.taam_rest_admin_ok(p_rest)) then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  -- 이 매장에 예약(좌석 행 · 초대)이 있는 회원만
  -- 초대는 **결제된 것만** 관계로 친다 — 초대 줄은 바로 그 파트너가 어느 회원에게나 넣을 수 있는 줄이라, 보낸 것만으로 관계가 되면 명부 훑기가 된다(적대 리뷰 재현)
  v_related := public._taam_pt_related(p_rest, p_uid);
  if not v_related then raise exception 'NOT_RELATED: 이 매장에 예약한 회원이 아닙니다' using errcode = '42501'; end if;
  select p.id, nullif(btrim(p.display_name), '') as display_name, to_jsonb(p)->>'phone' as phone, to_jsonb(p)->>'email' as email,
         to_jsonb(p)->>'membership_tier' as tier, to_jsonb(p)->>'nationality' as nationality, to_jsonb(p)->>'country' as country,
         to_jsonb(p)->>'display_name_en' as display_name_en, to_jsonb(p)->>'currency' as currency, p.created_at
    into v_p from public.profiles p where p.id = p_uid;
  if v_p.id is null then raise exception 'NOT_FOUND' using errcode = 'P0002'; end if;
  select coalesce(jsonb_agg(r order by (r->>'date') desc nulls last, (r->>'created_at') desc), '[]'::jsonb) into v_rows
    from (select public._taam_pt_row(t, p_rest) as r from public.tickets t
           where t.user_id = p_uid and t.restaurant_id::text = p_rest and lower(coalesce(t.status, '')) not in ('hold', 'expired')
             and public._taam_pt_member_row(t.purchase_id, t.extra_data) order by t.created_at desc limit 300) z;
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', i.id, 'status', i.status, 'date', public._taam_pu_visit_date(i.visit_date), 'time', i.visit_time, 'pax', i.pax,
                   'total', i.total_amount, 'created_at', i.created_at, 'paid_at', i.paid_at, 'cancelled_at', i.cancelled_at)) order by i.created_at desc), '[]'::jsonb) into v_inv
    from public.reservation_invites i where i.invitee_user_id = p_uid and i.restaurant_id::text = p_rest;
  return jsonb_build_object('ok', true, 'rest_id', p_rest,
    'member', jsonb_strip_nulls(jsonb_build_object('id', v_p.id, 'name', v_p.display_name, 'name_en', v_p.display_name_en, 'phone', v_p.phone, 'email', v_p.email,
                'tier', v_p.tier, 'nationality', v_p.nationality, 'country', v_p.country, 'currency', v_p.currency, 'joined_at', v_p.created_at)),
    'stats', jsonb_build_object(
      'visits', (select count(*) from public.tickets t where t.user_id = p_uid and t.restaurant_id::text = p_rest and (t.visit_status = 'attended' or lower(coalesce(t.status, '')) = 'used')),
      'no_shows', (select count(*) from public.tickets t where t.user_id = p_uid and t.restaurant_id::text = p_rest and t.visit_status = 'no_show'),
      'cancels', (select count(*) from public.tickets t where t.user_id = p_uid and t.restaurant_id::text = p_rest and lower(coalesce(t.status, '')) in ('cancelled', 'canceled')),
      'upcoming', (select count(*) from public.tickets t left join public.ticket_products tp on tp.id::text = t.ticket_product_id::text
                    where t.user_id = p_uid and t.restaurant_id::text = p_rest and lower(coalesce(t.status, '')) in ('active', 'manual', 'pending_confirm')
                      and coalesce(public._taam_pu_visit_date(t.reservation_date), public._taam_pu_visit_date(tp.date)) >= (now() at time zone 'Asia/Seoul')::date)),
    'rows', v_rows, 'invites', v_inv);
end $function$;
