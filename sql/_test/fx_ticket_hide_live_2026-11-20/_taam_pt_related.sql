CREATE OR REPLACE FUNCTION public._taam_pt_related(p_rest text, p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.profiles p where p.id = p_uid and coalesce(p.role, 'user') not in ('admin', 'superadmin', 'super_admin'))
     and (exists (select 1 from public.tickets t where t.user_id = p_uid and t.restaurant_id::text = p_rest and lower(coalesce(t.status, '')) not in ('hold', 'expired')
                    and public._taam_pt_member_row(t.purchase_id, t.extra_data))
          or exists (select 1 from public.reservation_invites i where i.invitee_user_id = p_uid and i.restaurant_id::text = p_rest and public._taam_invite_paid_evidence(i.id, p_uid)))
$function$;
