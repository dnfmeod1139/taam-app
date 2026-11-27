CREATE OR REPLACE FUNCTION public._taam_pt_row(t tickets, p_rest text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', t.id, 'pid', t.purchase_id, 'status', lower(coalesce(t.status, '')), 'visit_status', t.visit_status,
    'kind', case when coalesce(t.purchase_id, '') like 'MAN-%' then 'manual' when coalesce(t.purchase_id, '') like 'INV%' then 'invite'
                 when coalesce(t.purchase_id, '') like 'LINK-%' then 'link' when coalesce(t.purchase_id, '') like 'KSK-%' then 'settle' else 'app' end,
    'date', coalesce(public._taam_pu_visit_date(t.reservation_date), public._taam_pu_visit_date(tp.date)),
    'date_raw', coalesce(t.reservation_date, tp.date), 'time', coalesce(nullif(t.visit_time, ''), tp.time), 'pax', t.party_size, 'price', t.price,
    'tp_id', t.ticket_product_id, 'tp_label', tp.ticket_type,
    'uid', case when coalesce(t.purchase_id, '') ~ '^(MAN|KSK|INVH)-' then null   -- 운영 행의 user_id 는 어드민이다
                when public._taam_pt_admin_owned(t.user_id, t.purchase_id, t.extra_data) then null
                when coalesce(t.purchase_id, '') like 'LINK-%' and coalesce(t.extra_data->>'memberUid', '') = '' then null else t.user_id end,
    'buyer', case when public._taam_pt_admin_owned(t.user_id, t.purchase_id, t.extra_data) then '(운영 계정)' else coalesce(nullif(btrim(p.display_name), ''), nullif(btrim(t.buyer_name), '')) end,
    'phone', case when public._taam_pt_admin_owned(t.user_id, t.purchase_id, t.extra_data) then null else coalesce(nullif(btrim(to_jsonb(p)->>'phone'), ''), nullif(btrim(t.buyer_phone), '')) end,
    'tier', to_jsonb(p)->>'membership_tier',
    'created_at', t.created_at, 'cancelled_at', coalesce(t.cancelled_at, public._taam_sr_ts(t.extra_data->>'server_cancelled_at'), public._taam_sr_ts(t.extra_data->>'cancelled_at')),
    'cancel_reason', left(t.extra_data->>'cancel_reason', 120), 'cancelled_by', left(t.extra_data->>'cancelled_by_role', 20),
    'used_at', t.used_at, 'visit_marked_at', t.visit_marked_at,
    'memo', left(t.extra_data->>'admin_memo', 300), 'ttype', left(t.extra_data->>'ttype', 40),
    -- 돌려준 돈: 이 구매의 예치금 환불(원장 · 서버만 쓰는 표) + 카드 환불 완료 + 결제 링크 환불 — 예치금 잔액이 아니라 이 결제에 붙은 금액
    'refund_dep', (select sum(d.amount) from public.deposit_transactions d where d.user_id = t.user_id and d.amount > 0
                     and d.metadata->>'purchase_id' = t.purchase_id and d.change_type in ('ticket_refund', 'ticket_pax_change') and not (d.metadata ? 'fix')),
    'refund_card', case when t.extra_data->'card_refund_pending'->>'status' = 'done' then public._taam_pt_num(coalesce(t.extra_data->'card_refund_pending'->>'refunded_amount', t.extra_data->'card_refund_pending'->>'amount')) end,
    'card_refund_pending', case when t.extra_data->'card_refund_pending'->>'status' = 'pending' then public._taam_pt_num(t.extra_data->'card_refund_pending'->>'amount') end,
    'refund_link', (select c.refund_krw from public.kashikiri_charges c where c.id::text = t.extra_data->>'chargeId' limit 1),
    'pay_kind', case when coalesce(t.purchase_id, '') like 'LINK-%' or coalesce(t.purchase_id, '') like 'KSK-%' then 'card_link'
                     when public._taam_pt_num(t.extra_data->>'cardPaid') > 0 then 'card_mixed'
                     when coalesce(t.purchase_id, '') like 'MAN-%' then 'offline' else 'deposit' end
  ))
    from (select 1) z
    left join public.ticket_products tp on tp.id::text = t.ticket_product_id::text
    left join public.profiles p on p.id = t.user_id and coalesce(t.purchase_id, '') !~ '^(MAN|KSK|INVH)-' and not (coalesce(t.purchase_id, '') like 'LINK-%' and coalesce(t.extra_data->>'memberUid', '') = '')
                               and coalesce(p.role, 'user') not in ('admin', 'superadmin', 'super_admin')   -- 어드민 계정의 시험 구매에 그 사람 연락처를 붙이지 않는다(4차 리뷰)
   limit 1
$function$;
