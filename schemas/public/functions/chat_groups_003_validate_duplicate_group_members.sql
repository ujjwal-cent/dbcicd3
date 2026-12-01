-- DROP FUNCTION public.chat_groups_003_validate_duplicate_group_members(int8);

CREATE OR REPLACE FUNCTION public.chat_groups_003_validate_duplicate_group_members(p_chat_group_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
------------------------------------------------------------------
-- CURRENT CHAT GROUP
------------------------------------------------------------------
v_group_name TEXT;

v_owner_request_id BIGINT;
------------------------------------------------------------------
-- ROOT REQUEST
------------------------------------------------------------------
v_owner_path BIGINT[];

v_root_request_id BIGINT;
------------------------------------------------------------------
-- EXISTING GROUP
------------------------------------------------------------------
v_existing_group_id BIGINT;

begin
------------------------------------------------------------------
-- 1. GET CURRENT CHAT GROUP
------------------------------------------------------------------

    select
        cg.chat_group_name
    ,
        cg.ref_requests_in_record_id_chat_group_owner
    into
        v_group_name
    ,
        v_owner_request_id
from
    public.chat_groups cg
where
    cg.in_record_id = p_chat_group_id;
------------------------------------------------------------------
-- 2. CHAT GROUP MUST EXIST
------------------------------------------------------------------

    if not found then

        raise exception
            'Invalid chat_group_id %. Expected chat_groups.in_record_id.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. RESOLVE ROOT REQUEST
--
-- v4 is request-scoped, therefore pass the owner request ID.
------------------------------------------------------------------

    select
        h.full_path
    into
        v_owner_path
from
    public.chat_groups_requests_hierarchy_all_modules_v4(v_owner_request_id) h
where
    h.request_id = v_owner_request_id;
------------------------------------------------------------------
-- 4. ROOT REQUEST MUST BE RESOLVED
------------------------------------------------------------------

    if v_owner_path is null
or cardinality(v_owner_path) = 0
    then

        raise exception
            'Chat Group % invalid. Unable to determine root Request for owner %.'
,
            p_chat_group_id
,
            v_owner_request_id
    using ERRCODE = 'P0001';
end if;

v_root_request_id := v_owner_path[1];
------------------------------------------------------------------
-- 5. FIND EXISTING DUPLICATE CHAT GROUP
--
-- Duplicate means:
--
-- Same root Problem
-- +
-- Same Chat Group Name
--
-- Name comparison:
--     Case insensitive
--     Leading/trailing whitespace insensitive
--
-- Member set is intentionally NOT considered here.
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
            public.chat_groups_requests_hierarchy_all_modules_v4(
                cg.ref_requests_in_record_id_chat_group_owner::BIGINT
            ) h
        where
            h.request_id =
              cg.ref_requests_in_record_id_chat_group_owner::BIGINT
    ) hierarchy
        on
    true
where
    cg.in_record_id <> p_chat_group_id
    ----------------------------------------------------------------
    -- SAME CHAT GROUP NAME
    --
    -- Case insensitive + trimmed comparison
    ----------------------------------------------------------------
    and LOWER(BTRIM(cg.chat_group_name::TEXT))
          =
          LOWER(BTRIM(v_group_name::TEXT))
    ----------------------------------------------------------------
    -- SAME PROBLEM / ROOT REQUEST
    ----------------------------------------------------------------
    and hierarchy.full_path[1] = v_root_request_id
limit 1;
------------------------------------------------------------------
-- 6. REJECT DUPLICATE GROUP NAME
------------------------------------------------------------------

    if v_existing_group_id is not null then

        raise exception
            'Chat Group creation denied. Chat group name "%" already exists under root Request %. Existing Chat Group ID: %.'
,
            v_group_name
,
            v_root_request_id
,
            v_existing_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 7. SUCCESS
------------------------------------------------------------------

    return;
end;

$function$
;
