-- t_ticket_hide.sh 픽스처 ② — 라이브의 정책 · 함수 권한 · tickets 트리거(2026-11-20 pg_policies · ACL · pg_trigger). 함수 원문을 올린 **뒤**에 돌린다.
alter table public.ticket_access_lists enable row level security;
alter table public.member_bans enable row level security;
alter table public.visit_tier_rules enable row level security;
alter table public.tickets enable row level security;
alter table public.ticket_packages enable row level security;
alter table public.ticket_package_rounds enable row level security;

-- 라이브 정책(마이그레이션이 바꾸기 **전** 모양)
create policy "tal select" on public.ticket_access_lists for select to authenticated using (can_manage_ticket_access(ticket_id) or (user_id = auth.uid()));
create policy "tal insert" on public.ticket_access_lists for insert to authenticated with check (can_manage_ticket_access(ticket_id));
create policy "tal delete" on public.ticket_access_lists for delete to authenticated using (can_manage_ticket_access(ticket_id));
create policy mb_read  on public.member_bans for select to authenticated using ((user_id = auth.uid()) or _taam_uid_is_super());
create policy mb_write on public.member_bans for all to authenticated using (_taam_uid_is_super()) with check (_taam_uid_is_super());
create policy vtr_read  on public.visit_tier_rules for select to authenticated using (true);
create policy vtr_write on public.visit_tier_rules for all to authenticated using (_taam_uid_is_super()) with check (_taam_uid_is_super());
create policy tickets_insert_own on public.tickets for insert to authenticated with check ((auth.uid() = user_id) or is_superadmin());
create policy tickets_select_own on public.tickets for select to authenticated using ((auth.uid() = user_id) or is_superadmin());
create policy tickets_update_own on public.tickets for update to authenticated using ((auth.uid() = user_id) or is_superadmin()) with check ((auth.uid() = user_id) or is_superadmin());
create policy tpk_read on public.ticket_packages for select to authenticated using ((status = 'active') or is_super_admin(auth.uid()));
create policy tpkr_read on public.ticket_package_rounds for select to anon, authenticated using (true);

-- 라이브 함수 권한 중 기본(anon·authenticated·service_role 전부)과 다른 것
revoke execute on function public.taam_is_banned(uuid), public.taam_can_manage_ticket_as(text, uuid), public.taam_user_tier(uuid),
                           public.taam_rest_admin_ok(text), public._taam_fee_caller_ok(), public._taam_tp_seat_check(text, text),
                           public.taam_repurchase_release_targets(text) from public, anon;
revoke execute on function public.taam_rest_admin_ok_for(uuid, text) from public, anon, authenticated;
revoke execute on function public.taam_guard_ticket_hidden_round(), public.taam_guard_ticket_rest_pin() from public, anon, authenticated;
revoke execute on function public._taam_seat_visited_return(jsonb, text, text) from public, anon, authenticated;   -- 라이브 ACL: postgres · service_role 만
-- 파트너 조회(2026-11-21 라이브 ACL)
revoke execute on function public._taam_invite_paid_evidence(uuid, uuid), public._taam_pt_admin_owned(uuid, text, jsonb), public._taam_pt_member_row(text, jsonb),
                           public._taam_pt_num(text), public._taam_pt_related(text, uuid), public._taam_pt_row(public.tickets, text) from public, anon, authenticated;
revoke execute on function public._taam_sr_ts(text), public.taam_partner_member(text, uuid),
                           public.taam_partner_reservations(text, date, date, text, text) from public, anon;

-- 라이브 tickets 트리거 중 이 과제가 기대는 것 — 이름(= 실행 순서) 그대로
create trigger trg_taam_guard_ticket_hidden_round before insert or update of status, ticket_product_id on public.tickets
  for each row execute function public.taam_guard_ticket_hidden_round();
create trigger trg_taam_guard_ticket_insert before insert on public.tickets
  for each row execute function public.taam_guard_ticket_insert();
create trigger trg_taam_guard_ticket_rest_pin before insert on public.tickets
  for each row execute function public.taam_guard_ticket_rest_pin();
create trigger trg_taam_guard_ticket_round_open before insert or update of status, ticket_product_id on public.tickets
  for each row execute function public.taam_guard_ticket_round_open();
create trigger trg_taam_guard_ticket_tier before insert on public.tickets
  for each row execute function public.taam_guard_ticket_tier();
create trigger trg_touch_ticket_product after insert or update or delete on public.tickets
  for each row execute function public.touch_ticket_product_on_seat_change();

-- 라이브 ticket_products 트리거 중 열 지정 없이 모든 UPDATE 에 도는 둘 — 새로고침 신호(updated_at 만 바꾸는 UPDATE)가 지나가는 길
create trigger trg_enforce_ticket_approval before insert or update on public.ticket_products
  for each row execute function public.enforce_ticket_approval();
create trigger trg_taam_ticket_approval_notify after insert or update on public.ticket_products
  for each row execute function public.taam_ticket_approval_notify();
