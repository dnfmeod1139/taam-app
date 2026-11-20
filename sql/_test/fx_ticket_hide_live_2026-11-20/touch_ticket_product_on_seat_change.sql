CREATE OR REPLACE FUNCTION public.touch_ticket_product_on_seat_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_pid text;
begin
  v_pid := coalesce(new.ticket_product_id, old.ticket_product_id);
  if v_pid is null then
    return coalesce(new, old);
  end if;

  update public.ticket_products
     set updated_at = now()
   where id = v_pid;

  return coalesce(new, old);
end;
$function$;
