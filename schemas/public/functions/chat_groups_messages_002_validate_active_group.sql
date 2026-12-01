-- DROP FUNCTION public.chat_groups_messages_002_validate_active_group(int8);

CREATE OR REPLACE FUNCTION public.chat_groups_messages_002_validate_active_group(p_chat_group_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
    v_status TEXT;

begin
------------------------------------------------------------------
-- 1. GET CHAT GROUP STATUS
------------------------------------------------------------------

    select
        cg.status::TEXT
    into
        v_status
from
    public.chat_groups cg
where
    cg.in_record_id = p_chat_group_id;
------------------------------------------------------------------
-- 2. CHAT GROUP MUST EXIST
------------------------------------------------------------------

    if not found then

        raise exception
            'Reply denied. Chat Group % does not exist.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. CHAT GROUP MUST BE ACTIVE
------------------------------------------------------------------

    if v_status <> 'Active' then

        raise exception
            'Reply denied. Chat Group % is not Active. Current status: %.'
,
            p_chat_group_id
,
            v_status
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 4. VALIDATION PASSED
------------------------------------------------------------------

    return;
end;

$function$
;
