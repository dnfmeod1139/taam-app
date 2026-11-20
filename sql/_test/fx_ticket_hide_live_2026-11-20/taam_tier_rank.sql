CREATE OR REPLACE FUNCTION public.taam_tier_rank(p_tier text)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case upper(coalesce(btrim(p_tier), ''))
           when 'M' then 3
           when 'T' then 2
           when 'A' then 1
           else 0
         end
$function$;
