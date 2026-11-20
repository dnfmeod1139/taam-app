CREATE OR REPLACE FUNCTION public.taam_is_banned(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.member_bans b
     where b.user_id = p_user
       and (b.until is null or b.until >= (now() at time zone 'Asia/Seoul')::date)
  )
$function$;
