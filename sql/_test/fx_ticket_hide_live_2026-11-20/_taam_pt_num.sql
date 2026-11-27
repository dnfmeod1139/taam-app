CREATE OR REPLACE FUNCTION public._taam_pt_num(p text)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
AS $function$ select case when p ~ '^\s*-?\d{1,13}(\.\d+)?\s*$' then round(p::numeric, 2) end $function$;
