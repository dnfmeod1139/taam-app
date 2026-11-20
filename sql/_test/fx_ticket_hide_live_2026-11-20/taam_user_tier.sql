CREATE OR REPLACE FUNCTION public.taam_user_tier(p_user_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tier text;
  v_exp  timestamptz;
begin
  select upper(coalesce(btrim(p.membership_tier), '')), p.membership_expires_at
    into v_tier, v_exp
    from public.profiles p
   where p.id = p_user_id;

  if not found then return null; end if;

  if v_tier = 'M' then
    -- 만료일이 미래여야 M 이다. 아니면 T 로 내려앉힌다 (null 이 아니다)
    if v_exp is not null and v_exp > now() then return 'M'; end if;
    return 'T';
  end if;

  if v_tier in ('T','A') then return v_tier; end if;
  return null;
end;
$function$;
