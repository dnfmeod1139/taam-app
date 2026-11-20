CREATE OR REPLACE FUNCTION public.user_can_see_ticket(p_ticket_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select
    -- 슈퍼/어드민/파트너는 항상 보임
    public.can_manage_ticket_access(p_ticket_id)
    or
    -- 블랙리스트에 본인이 있으면 차단
    not exists (
      select 1 from public.ticket_access_lists
      where ticket_id = p_ticket_id
        and access_type = 'block'
        and user_id = auth.uid()
    )
    and
    -- allow 가 비어있으면 공개, 있으면 본인이 그 안에 있어야 함
    (
      not exists (
        select 1 from public.ticket_access_lists
        where ticket_id = p_ticket_id and access_type = 'allow'
      )
      or exists (
        select 1 from public.ticket_access_lists
        where ticket_id = p_ticket_id
          and access_type = 'allow'
          and user_id = auth.uid()
      )
    );
$function$;
