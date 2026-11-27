CREATE OR REPLACE FUNCTION public.taam_notify_repurchase_released()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_n int := 0;
begin
  with opened as (
    -- 판매 오픈 7일이 막 지난 티켓 (아직 방문 전 · 판매중)
    select tp.id::text as tid, tp.rest_name, tp.date as tdate
    from public.ticket_products tp
    where public.taam_repurchase_released(tp.id::text)
      and coalesce(tp.status,'') <> 'soldout'
      and public.taam_date_or_null(tp.date) >= current_date
  ),
  ins as (
    insert into public.notifications (user_id, type, title, body, url, payload)
    select g.user_id,
           'repurchase_released',
           '예약이 열렸습니다',
           coalesce(o.rest_name,'') || ' · ' || coalesce(o.tdate,'')
             || ' — 재구매 제한이 풀려 지금 예약하실 수 있습니다',
           '/',
           jsonb_build_object('ticket_product_id', o.tid, 'kind', 'repurchase_released')
    from opened o
    cross join lateral public.taam_repurchase_release_targets(o.tid) g
    where not exists (
      select 1 from public.notifications n
       where n.user_id = g.user_id
         and n.type = 'repurchase_released'
         and n.payload ->> 'ticket_product_id' = o.tid
    )
    returning 1
  )
  select count(*) into v_n from ins;
  return v_n;
end;
$function$;
