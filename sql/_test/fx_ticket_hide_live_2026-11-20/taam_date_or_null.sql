CREATE OR REPLACE FUNCTION public.taam_date_or_null(p_text text)
 RETURNS date
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
begin
  if p_text is null or btrim(p_text) = '' then return null; end if;
  return btrim(p_text)::date;
exception when others then
  return null;
end;
$function$;
