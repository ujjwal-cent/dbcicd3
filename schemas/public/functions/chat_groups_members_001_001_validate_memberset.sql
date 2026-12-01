-- DROP FUNCTION public.chat_groups_members_001_001_validate_memberset(int8);

CREATE OR REPLACE FUNCTION public.chat_groups_members_001_001_validate_memberset(p_chat_group_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
------------------------------------------------------------------
-- CORE ATTRIBUTES
------------------------------------------------------------------
v_owner BIGINT;

v_owner_module TEXT;

v_owner_status TEXT;

v_expected_status TEXT;

v_root_problem BIGINT;
------------------------------------------------------------------
-- MEMBERSHIP STATE
------------------------------------------------------------------
v_members BIGINT[];

v_member_count INTEGER;

v_owner_count INTEGER;

v_bad_members BIGINT[];

v_inactive_members BIGINT[];

begin
------------------------------------------------------------------
-- 1. LOAD CHAT GROUP OWNER
------------------------------------------------------------------
    select
        cg.ref_requests_in_record_id_chat_group_owner
    into
        v_owner
from
    public.chat_groups cg
where
    cg.in_record_id = p_chat_group_id;
------------------------------------------------------------------
-- CHAT GROUP MUST EXIST
------------------------------------------------------------------
    if not found then
        raise exception
            'Invalid chat_group_id %. Expected chat_groups.in_record_id.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 2. OWNER MUST EXIST
------------------------------------------------------------------
    if v_owner is null then
        raise exception
            'Chat Group % has no owner assigned.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. LOAD OWNER REQUEST MODULE + STATUS
------------------------------------------------------------------
    select
        r.module::text
    ,
        r.status::text
    into
        v_owner_module
    ,
        v_owner_status
from
    public.requests r
where
    r.in_record_id = v_owner;
------------------------------------------------------------------
-- OWNER REQUEST MUST EXIST
------------------------------------------------------------------
    if not found then
        raise exception
            'Chat Group % invalid. Owner request % does not exist.'
,
            p_chat_group_id
,
            v_owner
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 4. OWNER REQUEST STATUS RULE
--
-- Problem      -> Open
-- Everything else -> In Progress
------------------------------------------------------------------
    if v_owner_module = 'Problem' then
        v_expected_status := 'Open';
else
        v_expected_status := 'In Progress';
end if;

if v_owner_status is distinct
from
v_expected_status then
        raise exception
            'Chat Group % invalid. Owner request % (module "%") must be "%". Current status: "%".'
,
            p_chat_group_id
,
            v_owner
,
            v_owner_module
,
            v_expected_status
,
            v_owner_status
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 5. LOAD CHAT MEMBERS
------------------------------------------------------------------
    select
        array_agg(
            cgm.ref_requests_in_record_id_group_member
            order by cgm.ref_requests_in_record_id_group_member
        )
    into
        v_members
from
    public.chat_groups_members cgm
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id;
------------------------------------------------------------------
-- 6. CHAT GROUP MUST HAVE MEMBERS
------------------------------------------------------------------
    if v_members is null then
        raise exception
            'Chat Group % has no members.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 6.5. CHAT GROUP MUST HAVE AT LEAST TWO MEMBERS
------------------------------------------------------------------
    if cardinality(v_members) < 2 then
        raise exception
            'Chat Group % must have at least two members. Current member count: %.'
,
            p_chat_group_id
,
            cardinality(v_members)
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 7. OWNER MUST BE EXPLICIT MEMBER
------------------------------------------------------------------
    if not (
    v_owner = any(v_members)
) then
        raise exception
            'Chat Group % invalid. Owner % must be an explicit chat member.'
,
            p_chat_group_id
,
            v_owner
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 8. OWNER MUST BE MARKED AS CHAT GROUP OWNER
------------------------------------------------------------------
    select
    count(*)
    into
    v_owner_count
from
    public.chat_groups_members cgm
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id
    and cgm.ref_requests_in_record_id_group_member = v_owner
    and cgm.is_chat_group_owner is true;

if v_owner_count = 0 then
        raise exception
            'Chat Group % invalid. Owner request % must have is_chat_group_owner = TRUE.'
,
            p_chat_group_id
,
            v_owner
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 9. ONLY ONE CHAT GROUP OWNER
------------------------------------------------------------------
    select
    count(*)
    into
    v_owner_count
from
    public.chat_groups_members cgm
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id
    and cgm.is_chat_group_owner is true;

if v_owner_count <> 1 then
        raise exception
            'Chat Group % invalid. Exactly one chat group owner is required. Found %.'
,
            p_chat_group_id
,
            v_owner_count
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 10. NO DUPLICATE MEMBERS
------------------------------------------------------------------
    select
    count(*)
    into
    v_member_count
from
    public.chat_groups_members cgm
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id;

if v_member_count <> cardinality(v_members) then
        raise exception
            'Chat Group % invalid. Duplicate member requests are not allowed.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 11. IDENTIFY ROOT PROBLEM
--
-- Use:
-- public.chat_groups_requests_hierarchy_all_modules_v4()
------------------------------------------------------------------
    select
    h.root_parent
    into
    v_root_problem
from
    public.chat_groups_requests_hierarchy_all_modules_v4(v_owner) h
where
    h.request_id = v_owner
limit 1;

if v_root_problem is null then
        raise exception
            'Unable to determine root Problem for Chat Group owner %.'
,
            v_owner
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 12. ALL MEMBERS MUST HAVE VALID REQUEST STATUS
--
-- Problem       -> Open
-- Other modules -> In Progress
------------------------------------------------------------------
    select
    array_agg(
               cgm.ref_requests_in_record_id_group_member
               order by cgm.ref_requests_in_record_id_group_member
           )
    into
    v_inactive_members
from
    public.chat_groups_members cgm
join public.requests r
      on
    r.in_record_id =
         cgm.ref_requests_in_record_id_group_member
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id
    and r.status::text is distinct
from
          case
              when r.module::text = 'Problem'
                  then 'Open'
        else
                  'In Progress'
    end;

if v_inactive_members is not null then
        raise exception
            'Chat Group % invalid. Members % do not have the required request status.'
,
            p_chat_group_id
,
            v_inactive_members
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 13. ALL MEMBERS MUST ACTUALLY EXIST IN REQUESTS
------------------------------------------------------------------
    select
    array_agg(
               cgm.ref_requests_in_record_id_group_member
               order by cgm.ref_requests_in_record_id_group_member
           )
    into
    v_bad_members
from
    public.chat_groups_members cgm
left join public.requests r
      on
    r.in_record_id =
         cgm.ref_requests_in_record_id_group_member
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id
    and r.in_record_id is null;

if v_bad_members is not null then
        raise exception
            'Chat Group % invalid. Member requests % do not exist.'
,
            p_chat_group_id
,
            v_bad_members
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 14. ALL MEMBERS MUST BELONG TO SAME REQUEST TREE
--
-- Hierarchy comes exclusively from:
-- chat_groups_requests_hierarchy_all_modules_v4()
------------------------------------------------------------------
    select
    array_agg(
               cgm.ref_requests_in_record_id_group_member
               order by cgm.ref_requests_in_record_id_group_member
           )
    into
    v_bad_members
from
    public.chat_groups_members cgm
left join lateral
    (
        select
            h.request_id
            ,
            h.root_parent
        from
            public.chat_groups_requests_hierarchy_all_modules_v4(cgm.ref_requests_in_record_id_group_member) h
        where
            h.request_id =
              cgm.ref_requests_in_record_id_group_member
    ) h
      on
    true
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id
    and (
            h.request_id is null
            or h.root_parent is distinct
        from
            v_root_problem
    );

if v_bad_members is not null then
        raise exception
            'Chat Group % invalid. Members % are outside owner % hierarchy.'
,
            p_chat_group_id
,
            v_bad_members
,
            v_owner
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 15. FINAL OWNER CONSISTENCY CHECK
------------------------------------------------------------------
    if not exists (
    select
        1
    from
        public.chat_groups_members cgm
    where
        cgm.ref_chat_groups_in_record_id = p_chat_group_id
        and cgm.ref_requests_in_record_id_group_member = v_owner
        and cgm.is_chat_group_owner is true
        and cgm.is_active is true
) then
        raise exception
            'Chat Group % invalid. Owner % must be an active chat-group member.'
,
            p_chat_group_id
,
            v_owner
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- VALIDATION PASSED
------------------------------------------------------------------
    return;
end;

$function$
;
