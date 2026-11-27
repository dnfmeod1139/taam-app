CREATE OR REPLACE FUNCTION public.taam_ticket_visible(p_ticket_id text, p_user uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tp public.ticket_products%rowtype;
  v_rest text; v_aud jsonb; v_tiers jsonb; v_visit jsonb;
  v_my_tier text; v_my_visit text; v_need int; v_have int;
begin
  select * into v_tp from public.ticket_products where id = p_ticket_id;
  if not found then return false; end if;

  -- ⚠ auth.uid() 가 아니라 p_user 로서 따진다
  if public.taam_can_manage_ticket_as(p_ticket_id, p_user) then
    return true;
  end if;

  if public.taam_is_banned(p_user) then return false; end if;

  if exists (select 1 from public.ticket_access_lists
              where ticket_id = p_ticket_id and user_id = p_user
                and access_type = 'block') then
    return false;
  end if;

  if exists (select 1 from public.ticket_access_lists
              where ticket_id = p_ticket_id and access_type = 'allow') then
    return exists (select 1 from public.ticket_access_lists
                    where ticket_id = p_ticket_id and user_id = p_user
                      and access_type = 'allow');
  end if;

  v_rest := coalesce(v_tp.rest_id, v_tp.uploader_rest_id)::text;

  select case upper(coalesce(p.membership_tier, ''))
           when 'M' then 2 when 'T' then 1 else 0 end,
         upper(coalesce(p.membership_tier, ''))
    into v_have, v_my_tier
    from public.profiles p where p.id = p_user;
  v_have := coalesce(v_have, 0);

  if coalesce(v_tp.min_tier, '') <> '' then
    v_need := case upper(v_tp.min_tier) when 'M' then 2 when 'T' then 1 else 0 end;
    if v_have < v_need then return false; end if;
  end if;

  v_aud := v_tp.audience;
  if v_aud is null or coalesce(v_aud->>'mode', 'all') <> 'conditions' then
    return true;
  end if;

  v_tiers := v_aud->'tiers';
  if v_tiers is not null and jsonb_typeof(v_tiers) = 'array'
     and jsonb_array_length(v_tiers) > 0 then
    if not (v_tiers ? v_my_tier) then return false; end if;
  end if;

  v_visit := v_aud->'visit';
  if v_visit is not null and jsonb_typeof(v_visit) = 'array'
     and jsonb_array_length(v_visit) > 0 then
    if v_rest is null then return false; end if;
    v_my_visit := public.taam_visit_tier(p_user, v_rest);
    if not (v_visit ? v_my_visit) then return false; end if;
  end if;

  return true;
end;
$function$;
