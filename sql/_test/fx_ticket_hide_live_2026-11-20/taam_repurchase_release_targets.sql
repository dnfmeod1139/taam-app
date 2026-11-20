CREATE OR REPLACE FUNCTION public.taam_repurchase_release_targets(p_ticket_id text)
 RETURNS TABLE(user_id uuid, display_name text, prev_visit date, gap integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- 슈퍼어드민 · SQL Editor(postgres) · service_role 만. 회원·비로그인은 거절.
  if not ( public._taam_uid_is_super()
           or ( auth.uid() is null
                and ( session_user = 'postgres'
                      or coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb ->> 'role' = 'service_role' ) ) ) then
    raise exception '권한이 없습니다 (슈퍼어드민 전용)' using errcode = '42501';
  end if;
  return query
  with tk as (
    select tp.id::text as tid, tp.rest_id::text as rid,
           public.taam_date_or_null(tp.date) as tdate
    from public.ticket_products tp
    where tp.id::text = p_ticket_id
  ),
  tgt as (
    select distinct on (k.user_id)
           k.user_id,
           k.reservation_date::date as prev_visit,
           abs(k.reservation_date::date - tk.tdate) as gap
    from public.tickets k
    join tk on k.restaurant_id::text = tk.rid
    join public.restaurants r on r.id::text = tk.rid
    where k.user_id is not null
      and k.reservation_date is not null
      and tk.tdate is not null
      and coalesce(k.status,'') not in ('cancelled','canceled')
      and k.purchase_id not like 'MAN-%'
      and k.purchase_id not like 'INVH-%'
      and coalesce(k.extra_data ->> 'manualEntry', '') not in ('true','1')
      and coalesce(k.extra_data ->> 'inviteHold',  '') not in ('true','1')
      and coalesce(r.repurchase_day, 0) > 0
      and abs(k.reservation_date::date - tk.tdate) > 0
      and abs(k.reservation_date::date - tk.tdate) < r.repurchase_day
      -- 이미 이 티켓을 산 사람은 뺀다
      and not exists (
        select 1 from public.tickets b
         where b.user_id = k.user_id
           and b.ticket_product_id::text = tk.tid
           and coalesce(b.status,'') not in ('cancelled','canceled')
      )
    order by k.user_id, abs(k.reservation_date::date - tk.tdate)
  )
  select t.user_id,
         coalesce(p.display_name, '(이름 없음)'),
         t.prev_visit,
         t.gap
  from tgt t
  left join public.profiles p on p.id = t.user_id;
end;
$function$;
