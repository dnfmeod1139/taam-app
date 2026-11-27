-- 라이브 pg_get_functiondef 원문(2026-11-20 읽기 전용) — t_ticket_hide 픽스처에 없던 tickets 트리거 함수 + 확정 RPC
--   md5(prosrc): _taam_pu_visit_date b200c9f0… · taam_expire_seat_holds cc348e93… · taam_guard_invite_owner ab20134d… ·
--   taam_guard_invite_paid_seat 526268f7… · taam_guard_ticket_package 583a9dd8… · taam_guard_ticket_payfacts b43c845c… ·
--   taam_guard_ticket_row c34e544b… · taam_guard_repurchase 7c0a12f2… · taam_purchase_confirm_deposit ffaed7f0…
CREATE OR REPLACE FUNCTION public._taam_pu_visit_date(p_text text)
 RETURNS date
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
declare m text[]; d date;
begin
  if p_text is null then return null; end if;
  m := regexp_match(btrim(p_text), '^(\d{4})[.\-/](\d{1,2})[.\-/](\d{1,2})');
  if m is null then return null; end if;
  d := make_date(m[1]::int, m[2]::int, m[3]::int);
  if d < date '2020-01-01' or d > date '2100-01-01' then return null; end if;
  return d;
exception when others then
  return null;
end $function$
;
CREATE OR REPLACE FUNCTION public.taam_expire_seat_holds()
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_released int := 0;
begin
  with rel as (
    update public.tickets
       set status = 'cancelled'
     where status = 'hold'
       and purchase_id like 'PAYH-%'
       and created_at < now() - interval '5 minutes'
    returning 1
  )
  select count(*) into v_released from rel;

  return json_build_object('released', v_released, 'at', now());
end;
$function$
;
CREATE OR REPLACE FUNCTION public.taam_guard_invite_owner()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_owner uuid;
begin
  if coalesce(new.status, '') <> 'active' then return new; end if;
  if coalesce(new.extra_data->>'inviteId', '') = '' and coalesce(new.purchase_id, '') not like 'INV-%' then return new; end if;
  if coalesce(new.extra_data->>'inviteId', '') = '' then return new; end if;   -- 초대 id 없는 옛 INV- 행은 건드리지 않는다
  select i.invitee_user_id into v_owner from public.reservation_invites i where i.id::text = new.extra_data->>'inviteId';
  if v_owner is null then return new; end if;
  if new.user_id is distinct from v_owner then
    new.extra_data := coalesce(new.extra_data, '{}'::jsonb)
                      || jsonb_build_object('owner_guarded_at', now(), 'owner_was', coalesce(new.user_id::text, ''));
    new.user_id := v_owner;
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.taam_guard_invite_paid_seat()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := auth.uid(); v_inv record; v_net bigint;
begin
  if v_uid is null or coalesce(public.is_super_admin(v_uid), false) then return new; end if;
  if lower(coalesce(new.status, '')) <> 'active' then return new; end if;
  if tg_op = 'UPDATE' and lower(coalesce(old.status, '')) = 'active' then return new; end if;
  if coalesce(new.extra_data->>'inviteId', '') = '' then return new; end if;
  begin
    select i.id, i.invitee_user_id, i.total_amount into v_inv
      from public.reservation_invites i where i.id::text = new.extra_data->>'inviteId';
  exception when others then return new; end;
  if v_inv.id is null then return new; end if;
  if v_uid is distinct from v_inv.invitee_user_id then return new; end if;
  v_net := public._taam_invite_net_paid(v_inv.id, v_inv.invitee_user_id, nullif(new.purchase_id, ''));   -- 2차: 이 좌석의 구매 id 로 낸 결제만
  if v_net < coalesce(v_inv.total_amount, 0) then
    raise exception 'INVITE_NOT_PAID: 초대 결제가 확인되지 않아 좌석을 확정하지 않습니다 (이 구매로 낸 결제 %원 · 초대 합계 %원)', v_net, coalesce(v_inv.total_amount, 0)
      using errcode = '42501';
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.taam_guard_ticket_package()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_pkg  text;
  v_conf text := nullif(current_setting('taam.pkg_confirm', true), '');
  v_cx   text := nullif(current_setting('taam.pkg_cancel', true), '');
  v_gid  text;
  v_ns   text := lower(coalesce(new.status, ''));
  v_os   text;
begin
  if coalesce(new.purchase_id, '') !~ '^PAY' then return new; end if;
  if tg_op = 'INSERT' then
    if v_ns in ('cancelled', 'canceled', 'expired') then return new; end if;
    select r.package_id into v_pkg from public.ticket_package_rounds r join public.ticket_packages p on p.id = r.package_id and p.status = 'active'
     where r.ticket_product_id = new.ticket_product_id::text;
    if v_pkg is null then
      if new.extra_data ? 'pkg' and v_ns = 'hold' then new.extra_data := new.extra_data - 'pkg'; end if;   -- 연계 안 된 회차의 패키지 표시는 지운다(단일 홀드로)
      return new;
    end if;
    if v_ns = 'hold' and coalesce(new.extra_data->>'pkg', '') = v_pkg then return new; end if;
    if v_conf is not null and exists (select 1 from public.ticket_package_orders o where o.id = v_conf and new.purchase_id = any(o.purchase_ids)) then
      return new;
    end if;
    raise exception 'PACKAGE_ONLY: 이 회차는 패키지로만 구매할 수 있습니다' using errcode = '42501';
  end if;

  v_os := lower(coalesce(old.status, ''));
  -- ② 확정(active)으로 바뀌는 것 — 연계 회차 · 패키지 홀드 · 패키지 구매에 든 행은 패키지 확정 함수 안에서만
  if v_ns = 'active' and v_os <> 'active'
     -- 결제된 패키지 줄의 방문 표시(used·noshow …)를 되돌리는 것은 그대로 — 홀드 확정·취소 되살리기만 막는다
     and not (v_os not in ('hold', 'cancelled', 'canceled', 'expired', '')
              and exists (select 1 from public.ticket_package_orders o where o.purchase_ids @> array[new.purchase_id::text]
                                                                        and o.status = 'paid' and o.user_id = new.user_id)) then
    if exists (select 1 from public.ticket_package_rounds r join public.ticket_packages p on p.id = r.package_id and p.status = 'active'
                where r.ticket_product_id = new.ticket_product_id::text)
       or coalesce(old.extra_data, '{}'::jsonb) ? 'pkg'
       or exists (select 1 from public.ticket_package_orders o where o.purchase_ids @> array[new.purchase_id::text] and o.status in ('hold', 'paid')) then
      if v_conf is null or not exists (select 1 from public.ticket_package_orders o
                                         where o.id = v_conf and o.user_id = new.user_id and new.purchase_id = any(o.purchase_ids)) then
        raise exception 'PACKAGE_ONLY: 이 회차는 패키지로만 구매할 수 있습니다' using errcode = '42501';
      end if;
    end if;
  end if;

  -- ③ 결제된 패키지의 한 줄만 취소 · 인원 변경
  if (v_ns in ('cancelled', 'canceled') and v_os not in ('cancelled', 'canceled'))
     or new.party_size is distinct from old.party_size then
    select o.id into v_gid from public.ticket_package_orders o where o.purchase_ids @> array[new.purchase_id::text] and o.status = 'paid' limit 1;
    if v_gid is not null and v_cx is distinct from v_gid and auth.uid() is not null then
      if new.party_size is distinct from old.party_size then
        raise exception 'PACKAGE_PAX_LOCKED: 패키지 예약은 인원을 바꿀 수 없습니다 — 패키지를 취소하고 다시 예약해 주세요' using errcode = '42501';
      end if;
      if not coalesce(public.is_super_admin(auth.uid()), false) then
        raise exception 'PACKAGE_CANCEL_WHOLE: 패키지는 통째로만 취소할 수 있습니다' using errcode = '42501';
      end if;
    end if;
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.taam_guard_ticket_payfacts()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid  uuid := auth.uid();
  v_keys text[] := array['card_refund_pending','server_cancelled_at','order_id','cardPaid','depositUsed','paidBy','card_currency','card_amount_fx',
                         'super_admin_processed_at','super_admin_processed_by','deposit_return'];
  v_cx   boolean;
  v_old  jsonb; v_new jsonb; k text; v_member_owner boolean := false;
begin
  v_cx := lower(coalesce(new.status, '')) in ('cancelled', 'canceled') and lower(coalesce(old.status, '')) not in ('cancelled', 'canceled');
  if v_cx then
    new.extra_data := coalesce(new.extra_data, '{}'::jsonb) || jsonb_build_object('server_cancelled_at', now());
  end if;
  v_old := coalesce(old.extra_data, '{}'::jsonb); v_new := coalesce(new.extra_data, '{}'::jsonb);

  if v_uid is null then return new; end if;
  if coalesce(public.is_super_admin(v_uid), false) then
    if jsonb_typeof(v_new->'card_refund_pending') = 'object'
       and (v_old->'card_refund_pending' is null
            or (v_new->'card_refund_pending'->>'amount') is distinct from (v_old->'card_refund_pending'->>'amount')) then
      new.extra_data := jsonb_set(v_new, '{card_refund_pending,set_by_role}', '"superadmin"');
    end if;
    return new;
  end if;

  -- 소유자가 회원(어드민 아님)이면 더 막는다 — 인원 변경 기록 · 운영 행 표시(이것을 켜면 중복·시간대 가드가 그 행을 안 센다) · 회차·방문 시각
  --   (배포 전 리뷰: 회원이 자기 INV-/LINK- 행에 inviteHold 를 켜거나 memberUid 를 지우거나 회차·시각을 옮겨 같은 회차를 또 사던 길 · 앱의 회원 흐름은 이 칸들을 안 쓴다)
  --   매장 어드민의 인원 변경 함수 · 보낸 사람의 초대 시간 변경(INVH- 는 보낸 어드민 소유) · 초대 확정(소유자가 바뀌는 갱신)은 그대로.
  if v_uid = old.user_id and v_uid = new.user_id then
    select coalesce(role, 'user') not in ('admin', 'superadmin', 'super_admin') into v_member_owner from public.profiles where id = v_uid;
    v_member_owner := coalesce(v_member_owner, true);
  end if;
  if v_member_owner then
    v_keys := v_keys || array['pax_changes', 'card_refund_queue', 'inviteHold', 'manualEntry', 'kashikiri', 'linkInvite', 'memberUid'];
    if new.ticket_product_id::text is distinct from old.ticket_product_id::text then new.ticket_product_id := old.ticket_product_id; end if;
    if new.visit_time is distinct from old.visit_time then new.visit_time := old.visit_time; end if;
  end if;
  foreach k in array v_keys loop
    if k = 'server_cancelled_at' and v_cx then continue; end if;
    if k = 'card_refund_pending' and v_cx and v_old->'card_refund_pending' is null then
      if jsonb_typeof(v_new->'card_refund_pending') = 'object' then
        v_new := jsonb_set(v_new, '{card_refund_pending,set_by_role}', '"member"');
      end if;
      continue;
    end if;
    if (v_new->k) is distinct from (v_old->k) then
      if v_old ? k then v_new := jsonb_set(v_new, array[k], v_old->k); else v_new := v_new - k; end if;
    end if;
  end loop;
  new.extra_data := v_new;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.taam_guard_ticket_row()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  -- 서버(service_role · postgres · SECURITY DEFINER RPC · 좌석 트리거)는 막지 않는다
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if public._taam_uid_is_super() then
    return new;
  end if;

  -- ── 여기부터 회원·매장어드민 세션 ──────────────────────────────
  if new.user_id     is distinct from old.user_id
     or new.purchase_id is distinct from old.purchase_id then
    raise exception '예약의 소유자·구매ID 는 바꿀 수 없습니다' using errcode = '42501';
  end if;

  if coalesce(new.party_size, 0) is distinct from coalesce(old.party_size, 0) then
    raise exception '인원은 직접 바꿀 수 없습니다 (taam_change_party_size 를 쓰세요)'
      using errcode = '42501';
  end if;

  if new.restaurant_id is distinct from old.restaurant_id
     or new.reservation_date is distinct from old.reservation_date then
    raise exception '예약의 매장·날짜는 직접 바꿀 수 없습니다' using errcode = '42501';
  end if;

  if old.status = 'cancelled' and new.status is distinct from old.status then
    raise exception '취소된 예약은 되살릴 수 없습니다' using errcode = '42501';
  end if;

  -- 🔒 2026-09-13: 상태 전환은 「취소」만. 확정(hold→active)은 서버가 한다.
  --   종전에는 hold→active 를 회원에게 열어 두고 그 순간 price 변경도 허용했다 —
  --   price=0 으로 결제 없이 좌석을 확정할 수 있었다.
  if new.status is distinct from old.status and new.status <> 'cancelled' then
    raise exception '예약 상태는 취소만 직접 할 수 있습니다 (확정은 서버가 합니다)'
      using errcode = '42501';
  end if;

  -- 🔒 금액은 회원 세션에서 절대 바뀌지 않는다
  if coalesce(new.price, 0) is distinct from coalesce(old.price, 0) then
    raise exception '금액은 서버만 정합니다' using errcode = '42501';
  end if;

  return new;
end;
$function$
;
