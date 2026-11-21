CREATE OR REPLACE FUNCTION public._taam_sr_ts(p text)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE
AS $function$
begin
  if p is null or btrim(p) = '' then return null; end if;
  if p::timestamptz < timestamptz '2020-01-01' or p::timestamptz >= timestamptz '2100-01-01' then return null; end if;   -- infinity·만 년 뒤 같은 값은 버린다(화면·CSV 가 깨진다)
  return p::timestamptz;
exception when others then return null;
end $function$;
