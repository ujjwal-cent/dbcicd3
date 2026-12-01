-- DROP FUNCTION public.chat_groups_messages_003_validate_active_member(int8, int8);

CREATE OR REPLACE FUNCTION public.chat_groups_messages_003_validate_active_member(p_chat_group_id bigint, p_request_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
------------------------------------------------------------------
-- 1. REQUEST MUST BE AN ACTIVE MEMBER OF THE CHAT GROUP
------------------------------------------------------------------

    if not exists
    (
    select
        1
    from
        public.chat_groups_members cgm
    where
        cgm.ref_chat_groups_in_record_id = p_chat_group_id
        and cgm.ref_requests_in_record_id_group_member = p_request_id
        and cgm.is_active is true
)
    then

        raise exception
            'Reply denied. Request % is not an active member of Chat Group %.'
,
            p_request_id
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 2. VALIDATION PASSED
------------------------------------------------------------------

    return;
end;

$function$
;
