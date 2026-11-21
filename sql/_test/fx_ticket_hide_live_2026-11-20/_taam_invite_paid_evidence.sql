CREATE OR REPLACE FUNCTION public._taam_invite_paid_evidence(p_inv uuid, p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.tickets t where t.user_id = p_uid and t.extra_data->>'inviteId' = p_inv::text and lower(coalesce(t.status, '')) not in ('hold', 'expired'))
      or exists (select 1 from public.deposit_transactions d where d.user_id = p_uid and d.amount < 0 and d.change_type = 'ticket_purchase'
                   and (d.metadata->>'invite_id' = p_inv::text or coalesce(d.metadata->>'purchase_id', '') like 'INV-' || left(p_inv::text, 8) || '%'))
$function$;
