-- DROP FUNCTION public.app_chat_groups_check_group_name_exists(int8, text);

CREATE OR REPLACE FUNCTION public.app_chat_groups_check_group_name_exists(p_request_id bigint, p_chat_group_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
------------------------------------------------------------------
-- REQUEST HIERARCHY
------------------------------------------------------------------
v_request_path BIGINT[];

v_root_request_id BIGINT;
------------------------------------------------------------------
-- EXISTING GROUP
------------------------------------------------------------------
v_existing_group_id BIGINT;

begin
------------------------------------------------------------------
-- 1. RESOLVE REQUEST HIERARCHY
------------------------------------------------------------------
    select
        h.full_path
    into
        v_request_path
from
    public.chat_groups_requests_hierarchy_all_modules_v4(p_request_id) h
where
    h.request_id = p_request_id;
------------------------------------------------------------------
-- 2. REQUEST MUST EXIST IN THE HIERARCHY
------------------------------------------------------------------
    if v_request_path is null
or cardinality(v_request_path) = 0
    then
        raise exception
            'Unable to determine Problem hierarchy for Request %.'
,
            p_request_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. RESOLVE ROOT PROBLEM
------------------------------------------------------------------
v_root_request_id := v_request_path[1];
------------------------------------------------------------------
-- 4. CHECK CHAT GROUP NAME
--
-- Same root Problem
-- +
-- Same group name
--
-- Name comparison is:
--     - Case insensitive
--     - Leading/trailing whitespace insensitive
------------------------------------------------------------------
    select
        cg.in_record_id
    into
        v_existing_group_id
from
    public.chat_groups cg
join lateral
    (
        select
            h.full_path
        from
            public.chat_groups_requests_hierarchy_all_modules_v4(cg.ref_requests_in_record_id_chat_group_owner) h
        where
            h.request_id =
              cg.ref_requests_in_record_id_chat_group_owner
    ) hierarchy
        on
    true
where
    hierarchy.full_path[1] = v_root_request_id
    and LOWER(BTRIM(cg.chat_group_name::TEXT))
          =
          LOWER(BTRIM(p_chat_group_name::TEXT))
limit 1;
------------------------------------------------------------------
-- 5. RETURN RESULT
------------------------------------------------------------------
    return v_existing_group_id is not null;
end;

$function$
;
