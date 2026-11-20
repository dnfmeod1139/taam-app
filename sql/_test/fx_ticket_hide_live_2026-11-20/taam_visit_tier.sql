CREATE OR REPLACE FUNCTION public.taam_visit_tier(p_user uuid, p_restaurant text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int; v_rep int; v_reg int;
begin
  v_n := public.taam_visit_count(p_user, p_restaurant);

  select repeat_min, regular_min into v_rep, v_reg
    from public.visit_tier_rules where restaurant_id = p_restaurant;
  if not found then
    select repeat_min, regular_min into v_rep, v_reg
      from public.visit_tier_rules where restaurant_id = '*';
  end if;
  v_rep := coalesce(v_rep, 1);
  v_reg := coalesce(v_reg, 3);

  if v_n >= v_reg then return 'regular';
  elsif v_n >= v_rep then return 'repeat';
  else return 'first';
  end if;
end;
$function$;
