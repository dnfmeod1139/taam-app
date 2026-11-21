CREATE OR REPLACE FUNCTION public._taam_pt_member_row(p_pid text, p_ed jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select coalesce(p_pid, '') !~ '^(MAN|KSK|INVH)-' and not (coalesce(p_pid, '') like 'LINK-%' and coalesce(p_ed->>'memberUid', '') = '')
$function$;
