CREATE OR REPLACE FUNCTION public._taam_pu_visit_date(p_text text)
 RETURNS date
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
declare m text[]; d date;
begin
  if p_text is null then return null; end if;
  m := regexp_match(btrim(p_text), '^(\d{4})[.\-/](\d{1,2})[.\-/](\d{1,2})');
  if m is null then return null; end if;
  d := make_date(m[1]::int, m[2]::int, m[3]::int);
  if d < date '2020-01-01' or d > date '2100-01-01' then return null; end if;
  return d;
exception when others then
  return null;
end $function$;
