CREATE OR REPLACE FUNCTION public.taam_partner_reservations(p_rest text, p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date, p_q text DEFAULT NULL::text, p_status text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb; v_q text := lower(btrim(coalesce(p_q, ''))); v_qd text := regexp_replace(coalesce(p_q, ''), '\D', '', 'g');
begin
  if not (public._taam_uid_is_super() or public.taam_rest_admin_ok(p_rest)) then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if p_from is not null and p_to is not null and p_to <= p_from then raise exception 'BAD_RANGE' using errcode = '22023'; end if;
  select coalesce(jsonb_agg(r order by (r->>'date') desc nulls last, (r->>'time') desc nulls last, (r->>'created_at') desc), '[]'::jsonb) into v
    from (
      select public._taam_pt_row(t, p_rest) as r
        from public.tickets t
        left join public.ticket_products tp on tp.id::text = t.ticket_product_id::text
        left join public.profiles p on p.id = t.user_id and public._taam_pt_member_row(t.purchase_id, t.extra_data)   -- 운영 행은 어드민 프로필로 찾지 않는다
                                   and coalesce(p.role, 'user') not in ('admin', 'superadmin', 'super_admin')
       where t.restaurant_id::text = p_rest
         and lower(coalesce(t.status, '')) not in ('hold', 'expired')
         and (p_from is null or coalesce(public._taam_pu_visit_date(t.reservation_date), public._taam_pu_visit_date(tp.date)) >= p_from)
         and (p_to   is null or coalesce(public._taam_pu_visit_date(t.reservation_date), public._taam_pu_visit_date(tp.date)) <  p_to)
         and (coalesce(p_status, '') = '' or
              (p_status = 'cancelled' and lower(coalesce(t.status, '')) in ('cancelled', 'canceled')) or
              (p_status = 'active' and lower(coalesce(t.status, '')) in ('active', 'manual', 'used', 'pending_confirm')) or
              (p_status = 'noshow' and t.visit_status = 'no_show') or
              (p_status = 'visited' and (t.visit_status = 'attended' or lower(coalesce(t.status, '')) = 'used')))
         and (v_q = '' or lower(coalesce(p.display_name, '')) like '%' || v_q || '%'
              or (not public._taam_pt_admin_owned(t.user_id, t.purchase_id, t.extra_data) and lower(coalesce(t.buyer_name, '')) like '%' || v_q || '%')
              or lower(coalesce(t.purchase_id, '')) like '%' || v_q || '%' or lower(coalesce(to_jsonb(p)->>'email', '')) like '%' || v_q || '%'
              or (length(v_qd) >= 4 and (regexp_replace(coalesce(to_jsonb(p)->>'phone', ''), '\D', '', 'g') like '%' || v_qd || '%'
                                         or (not public._taam_pt_admin_owned(t.user_id, t.purchase_id, t.extra_data) and regexp_replace(coalesce(t.buyer_phone, ''), '\D', '', 'g') like '%' || v_qd || '%'))))
       order by t.created_at desc
       limit 1500) z;
  return jsonb_build_object('ok', true, 'rest_id', p_rest, 'rows', v, 'generated_at', now());
end $function$;
