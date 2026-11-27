CREATE OR REPLACE FUNCTION public._taam_ticket_is_ops(p_purchase_id text, p_extra jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case when coalesce(p_purchase_id, '') ~ '^PAY' then false
         else (coalesce(p_purchase_id, '') ~ '^(KSK|MAN|INVH)-'
               or (coalesce(p_purchase_id, '') ~ '^LINK-' and coalesce(nullif(p_extra ->> 'memberUid', ''), '') = '')
               or coalesce(p_extra ->> 'manualEntry', '') in ('true','1')
               or coalesce(p_extra ->> 'inviteHold',  '') in ('true','1')
               or coalesce(p_extra ->> 'kashikiri',   '') in ('true','1')
               or (coalesce(p_extra ->> 'linkInvite',  '') in ('true','1') and coalesce(nullif(p_extra ->> 'memberUid', ''), '') = ''))
         end
$function$;
