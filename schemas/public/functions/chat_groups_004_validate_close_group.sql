-- DROP FUNCTION public.chat_groups_004_validate_close_group(int8, int8);

CREATE OR REPLACE FUNCTION public.chat_groups_004_validate_close_group(p_chat_group_id bigint, p_request_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
    v_group_status TEXT;

v_owner_request_id BIGINT;

v_request_exists BOOLEAN;

v_owner_membership_count BIGINT;

v_owner_membership_request_id BIGINT;

begin
------------------------------------------------------------------
-- 1. INPUT VALIDATION
------------------------------------------------------------------

    if p_chat_group_id is null
or p_chat_group_id <= 0 then
        raise exception
            'Chat Group closure denied. A valid Chat Group ID is required.'
    using ERRCODE = 'P0001';
end if;

if p_request_id is null
or p_request_id <= 0 then
        raise exception
            'Chat Group closure denied. A valid performing Request ID is required.'
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 2. FETCH CHAT GROUP
------------------------------------------------------------------

    select
        cg.status::TEXT
    ,
        cg.ref_requests_in_record_id_chat_group_owner::BIGINT
    into
        v_group_status
    ,
        v_owner_request_id
from
    public.chat_groups cg
where
    cg.in_record_id = p_chat_group_id;
------------------------------------------------------------------
-- 3. CHAT GROUP MUST EXIST
------------------------------------------------------------------

    if not found then
        raise exception
            'Chat Group closure denied. Chat Group % does not exist.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 4. CHAT GROUP MUST BE ACTIVE
------------------------------------------------------------------

    if v_group_status is distinct
from
'Active' then
        raise exception
            'Chat Group closure denied. Chat Group % must be Active. Current status: %.'
,
            p_chat_group_id
,
            v_group_status
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 5. CHAT GROUP MUST HAVE AN OWNER REQUEST
------------------------------------------------------------------

    if v_owner_request_id is null then
        raise exception
            'Chat Group closure denied. Chat Group % has no owner Request.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 6. OWNER REQUEST MUST EXIST
------------------------------------------------------------------

    select
    exists (
        select
            1
        from
            public.requests r
        where
            r.in_record_id = v_owner_request_id
    )
    into
    v_request_exists;

if not v_request_exists then
        raise exception
            'Chat Group closure denied. Owner Request % does not exist for Chat Group %.'
,
            v_owner_request_id
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 7. ONLY CHAT OWNER REQUEST CAN CLOSE THE GROUP
------------------------------------------------------------------

    if p_request_id is distinct
from
v_owner_request_id then
        raise exception
            'Chat Group closure denied. Only owner Request % can close Chat Group %. Performing Request: %.'
,
            v_owner_request_id
,
            p_chat_group_id
,
            p_request_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 8. VALIDATE ACTIVE OWNER MEMBERSHIP
------------------------------------------------------------------

    select
        COUNT(*)
    ,
        MIN(cgm.ref_requests_in_record_id_group_member::BIGINT)
    into
        v_owner_membership_count
    ,
        v_owner_membership_request_id
from
    public.chat_groups_members cgm
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id
    and cgm.is_chat_group_owner is true
    and cgm.is_active is true;

if v_owner_membership_count = 0 then
        raise exception
            'Chat Group closure denied. Chat Group % has no active owner membership.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;

if v_owner_membership_count > 1 then
        raise exception
            'Chat Group closure denied. Chat Group % has multiple active owner memberships (% found).'
,
            p_chat_group_id
,
            v_owner_membership_count
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 9. OWNER MEMBERSHIP MUST MATCH GROUP OWNER REQUEST
------------------------------------------------------------------

    if v_owner_membership_request_id is distinct
from
v_owner_request_id then
        raise exception
            'Chat Group closure denied. Owner membership Request % does not match Chat Group owner Request % for Chat Group %.'
,
            v_owner_membership_request_id
,
            v_owner_request_id
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 10. VALIDATION PASSED
------------------------------------------------------------------

    raise notice
        'Chat Group closure validation passed. Chat Group %, Owner Request %.'
,
        p_chat_group_id
,
        v_owner_request_id;

return;
end;

$function$
;
