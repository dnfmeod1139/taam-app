CREATE OR REPLACE FUNCTION public.taam_tier_is_open(p_min_tier text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select upper(coalesce(btrim(p_min_tier), '')) = 'A'
$function$;
