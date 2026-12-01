-- DROP FUNCTION public.chat_groups_001_validate_owner_request(record_id);

CREATE OR REPLACE FUNCTION public.chat_groups_001_validate_owner_request(p_request_id record_id)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
    v_request_status text;

v_request_module text;

v_expected_status text;

begin
------------------------------------------------------------------
-- Request owner is mandatory
------------------------------------------------------------------
    if p_request_id is null then
        raise exception
            'Chat group creation denied. ref_requests_in_record_id_chat_group_owner is required.'
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- Resolve request module and status
------------------------------------------------------------------
    select
        r.module::text
    ,
        r.status::text
    into
        v_request_module
    ,
        v_request_status
from
    public.requests r
where
    r.in_record_id = p_request_id;
------------------------------------------------------------------
-- Request must exist
------------------------------------------------------------------
    if not found then
        raise exception
            'Chat group creation denied. Request % does not exist.'
,
            p_request_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- Determine expected status
--
-- Problem      → Open
-- All others   → In Progress
------------------------------------------------------------------
    if v_request_module = 'Problem' then

        v_expected_status := 'Open';
else

        v_expected_status := 'In Progress';
end if;
------------------------------------------------------------------
-- Validate request status
------------------------------------------------------------------
    if v_request_status is distinct
from
v_expected_status then

        raise exception
            'Chat group creation denied. Request % (module "%") must be "%". Current status: "%".'
,
            p_request_id
,
            v_request_module
,
            v_expected_status
,
            v_request_status
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- Validation passed
------------------------------------------------------------------
    return;
end;

$function$
;
