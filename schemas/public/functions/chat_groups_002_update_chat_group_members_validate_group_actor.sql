-- DROP FUNCTION public.chat_groups_002_update_chat_group_members_validate_group_actor(int8, int8);

CREATE OR REPLACE FUNCTION public.chat_groups_002_update_chat_group_members_validate_group_actor(p_chat_group_id bigint, p_request_id bigint)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
begin
-- Original active_group validation
    if p_chat_group_id is null
or p_chat_group_id <= 0 then
        raise exception
            'A volid chat group id is required.'
    using ERRCODE = 'P0001';
end if;

if not exists (
    select
        1
    from
        public.chat_groups cg
    where
        cg.in_record_id = p_chat_group_id
        and cg.status = 'Active'
) then
        raise exception
            'Chat Group % does not exist or is not active.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;

raise notice
        'Rule passed: Chat Group % is active.'
,
        p_chat_group_id;
-- Original active_member validation
    if p_chat_group_id is null
or p_chat_group_id <= 0 then
        raise exception
            'A valid Chat Group ID is required.'
    using ERRCODE = 'P0001';
end if;

if p_request_id is null
or p_request_id <= 0 then
        raise exception
            'A valid Request ID is required.'
    using ERRCODE = 'P0001';
end if;

if not exists (
    select
        1
    from
        public.chat_groups_members cgm
    where
        cgm.ref_chat_groups_in_record_id = p_chat_group_id
        and cgm.ref_requests_in_record_id_group_member = p_request_id
        and cgm.is_active is true
        and cgm.removed_date_time is null
) then
        raise exception
            'Request % is not an active member of Chat Group %.'
,
            p_request_id
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;

raise notice
        'Rule 1 passed: Request % is an active member of Chat Group %.'
,
        p_request_id
,
        p_chat_group_id;

return;
end;

$function$
;
