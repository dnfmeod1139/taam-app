-- t_ticket_hide.sh 픽스처 ① — 라이브 모양의 표(2026-11-20 information_schema · 규칙·가드가 보는 칸만). 자료 없음.
--   함수 원문은 fx_ticket_hide_live_2026-11-20/*.sql(라이브 pg_get_functiondef 그대로) · 정책·권한·트리거는 fx_ticket_hide_wiring.sql.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
  -- 앱 세션 흉내(PostgREST 의 authenticator 처럼 session_user 가 postgres 가 아니다 — _taam_fee_caller_ok 의 서버 판정이 실제처럼 돈다)
  if not exists (select 1 from pg_roles where rolname = 'taam_t_authn') then create role taam_t_authn login noinherit; end if;
end $$;
grant anon, authenticated, service_role to taam_t_authn;

-- Supabase 의 기본 권한(pg_default_acl · 라이브 확인): 새 표·함수·시퀀스에 anon · authenticated · service_role 권한이 붙는다.
--   이걸 흉내 내야 「명시해서 거두지 않으면 열려 있다」가 테스트에 잡힌다.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;

create schema auth;
grant usage on schema auth to anon, authenticated, service_role;
create table auth.users (id uuid primary key);
create or replace function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('taam.uid', true), '')::uuid $$;

create table public.profiles (
  id uuid primary key, display_name text, phone text, email text, role text default 'member',
  membership_deposit_balance bigint not null default 0, general_deposit_balance bigint not null default 0,
  membership_tier text, membership_expires_at timestamptz, guest_expires_at timestamptz,
  deleted_at timestamptz, notif_prefs jsonb not null default '{}'::jsonb, is_test boolean not null default false,
  created_at timestamptz default now());
create table public.restaurants (id uuid primary key, name text, guest_seat_allowed boolean not null default false, repurchase_day int default 0);
create table public.ticket_products (
  id text primary key, rest_id uuid, rest_name text, status text not null default 'active', date text, time text, total_pax int,
  uploader_rest_id uuid, created_at timestamptz default now(), updated_at timestamptz default now(),
  min_tier text, auto_soldout boolean not null default false, sale_state text, sale_open_at text, audience jsonb,
  guest_open boolean not null default false, guest_open_reason text, guest_price int, guest_seat_qty int not null default 0,
  repurchase_open boolean not null default false, approved_by uuid, approved_at timestamptz, review_note text, ticket_type text);
create table public.tickets (
  id uuid primary key default gen_random_uuid(), user_id uuid not null, restaurant_id text not null, restaurant_name text,
  reservation_date text, party_size int default 2, status text not null default 'active', purchase_id text, price int not null default 0,
  created_at timestamptz default now(), ticket_product_id text, ticket_type text, visit_time text, extra_data jsonb,
  visit_status text, visit_marked_at timestamptz, visit_marked_by uuid, buyer_name text, buyer_phone text,
  cancelled_at timestamptz, used_at timestamptz);
create index on public.tickets (user_id);
create index on public.tickets (ticket_product_id);
create table public.ticket_access_lists (
  id uuid primary key default gen_random_uuid(), ticket_id text not null,
  user_id uuid not null references auth.users (id) on delete cascade,
  access_type text not null check (access_type in ('allow', 'block')),
  added_by uuid references auth.users (id), added_at timestamptz not null default now(),
  unique (ticket_id, user_id, access_type));
create index idx_tal_ticket_type on public.ticket_access_lists (ticket_id, access_type);
create index idx_tal_user_type   on public.ticket_access_lists (user_id, access_type);
create table public.member_bans (
  user_id uuid primary key references auth.users (id) on delete cascade,
  reason text, banned_at timestamptz not null default now(), banned_by uuid, until date);
create table public.visit_tier_rules (
  restaurant_id text primary key, repeat_min int not null default 1, regular_min int not null default 3,
  updated_at timestamptz not null default now(), updated_by uuid,
  constraint visit_tier_rules_order check (regular_min >= repeat_min and repeat_min >= 1));
create table public.admin_grants (
  id uuid primary key default gen_random_uuid(), user_id uuid not null, rest_id text, venue_id text, status text not null default 'pending');
create table public.reservation_requests (
  id uuid primary key default gen_random_uuid(), user_id uuid, status text default 'pending', venue_id text, visit_status text);
create table public.kashikiri_charges (id uuid primary key default gen_random_uuid(), link_invite boolean, status text, refund_krw bigint);
-- 2026-11-21 수정 1차: 카드 확정 폴백의 주문 표 · 파트너 조회(taam_partner_member · _reservations · _taam_pt_row)가 읽는 표
create table public.payment_orders (
  order_id text primary key, user_id uuid, purpose text, amount bigint, currency text, status text default 'pending', metadata jsonb, created_at timestamptz default now(),
  settle_krw bigint, fail_reason text, payment_key text, method text, receipt_url text, approved_at timestamptz, fx_rate numeric, updated_at timestamptz default now());
-- 2026-11-21 수정 2차: 패키지 묶음(taam_package_start 가 넣는다 · 라이브 칸 그대로) · 대관 게스트 시트(taam_kashikiri_import_teams 가 쓰는 칸)
create table public.ticket_package_orders (
  id text primary key, package_id text, user_id uuid, pax int, status text default 'hold', purchase_ids text[], items jsonb default '[]'::jsonb,
  total bigint default 0, deposit_used bigint default 0, card_paid bigint default 0, order_id text, paid_at timestamptz, cancelled_at timestamptz,
  cancel jsonb, card_refund jsonb, fail_reason text, expires_at timestamptz default (now() + interval '20 minutes'),
  created_at timestamptz default now(), updated_at timestamptz default now());
create table public.kashikiri_events (
  id uuid primary key default gen_random_uuid(), venue_id text, venue_name text, event_date date, ticket_product_id text, total_pax int default 0,
  status text default 'draft', updated_at timestamptz default now());
create table public.kashikiri_teams (
  id uuid primary key default gen_random_uuid(), event_id uuid, seq int default 1, host_user_id uuid, host_label text, pax int default 1, ticket_id text,
  created_at timestamptz default now());
create table public.kashikiri_guests (
  id uuid primary key default gen_random_uuid(), team_id uuid, seq int default 1, display_name text, user_id uuid, is_host boolean default false,
  visit_count int default 0, created_at timestamptz default now());
create table public.reservation_invites (
  id uuid primary key default gen_random_uuid(), invitee_user_id uuid, restaurant_id text, status text, visit_date text, visit_time text,
  pax int, total_amount int, created_at timestamptz default now(), paid_at timestamptz, cancelled_at timestamptz);
create table public.deposit_transactions (
  id uuid primary key default gen_random_uuid(), user_id uuid, amount bigint, change_type text, metadata jsonb, created_at timestamptz default now());
create table public.ticket_packages (
  id text primary key, title text not null, status text not null default 'active' check (status in ('active', 'unlinked')),
  rounds text[] not null default '{}', created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table public.ticket_package_rounds (
  ticket_product_id text primary key, package_id text not null references public.ticket_packages (id) on delete cascade, sort int not null default 0);
create index ticket_package_rounds_pkg_idx on public.ticket_package_rounds (package_id);
create table public.ticket_restock_events (
  id bigserial primary key, ticket_product_id text, status text default 'pending', reason text, made int,
  created_at timestamptz default now(), processed_at timestamptz);
create table public.notifications (
  id uuid primary key default gen_random_uuid(), user_id uuid, type text, title text, body text, url text, payload jsonb,
  created_at timestamptz default now());

-- 대역(라이브 원문이 아니다): 취소표 판정 — 수신자 거르기(taam_ticket_restock_process)만 보려고 언제나 「보낼 만하다」로 답한다
create or replace function public.taam_ticket_restock_check(p text) returns jsonb language sql stable as $$
  select jsonb_build_object('ok', true, 'min_tier', coalesce((select min_tier from public.ticket_products where id = p), ''),
                            'rest', 'R', 'date', '2027.01.01', 'time', '18:00', 'seats_left', 1) $$;
