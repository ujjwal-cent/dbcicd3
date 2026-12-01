-- DROP FUNCTION public.chat_groups_members_002_001_intermediary_validations(int8);

CREATE OR REPLACE FUNCTION public.chat_groups_members_002_001_intermediary_validations(p_chat_group_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$

declare
------------------------------------------------------------------
-- CHAT GROUP
------------------------------------------------------------------
v_owner bigint;
------------------------------------------------------------------
-- REQUEST PATHS
------------------------------------------------------------------
v_owner_path bigint[];

v_member_path bigint[];
------------------------------------------------------------------
-- LINEAGE
------------------------------------------------------------------
v_lca bigint;

v_required bigint[];

v_present bigint[];

v_missing bigint[];
------------------------------------------------------------------
-- MEMBER
------------------------------------------------------------------
v_member_id bigint;

begin
------------------------------------------------------------------
-- 1. RESOLVE CHAT GROUP OWNER
------------------------------------------------------------------
    select
        cg.ref_requests_in_record_id_chat_group_owner
    into
        v_owner
from
    public.chat_groups cg
where
    cg.in_record_id = p_chat_group_id;

if not found then
        raise exception
            'Invalid chat_group_id %. Expected chat_groups.in_record_id.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 2. OWNER IS REQUIRED
------------------------------------------------------------------
    if v_owner is null then
        raise exception
            'Chat Group % has no owner assigned.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. OWNER MUST BE AN ACTIVE OWNER MEMBER
------------------------------------------------------------------
    if not exists
    (
    select
        1
    from
        public.chat_groups_members cgm
    where
        cgm.ref_chat_groups_in_record_id = p_chat_group_id
        and cgm.ref_requests_in_record_id_group_member = v_owner
        and cgm.is_chat_group_owner is true
        and cgm.is_active is true
)
    then
        raise exception
            'Chat Group % invalid. Owner % is missing as active chat group owner member.'
,
            p_chat_group_id
,
            v_owner
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 4. EXACTLY ONE CHAT GROUP OWNER
------------------------------------------------------------------
    if
    (
    select
        count(*)
    from
        public.chat_groups_members cgm
    where
        cgm.ref_chat_groups_in_record_id = p_chat_group_id
        and cgm.is_chat_group_owner is true
) <> 1
    then
        raise exception
            'Chat Group % invalid. Exactly one chat group owner is required.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 5. LOAD PRESENT MEMBERS
------------------------------------------------------------------
    select
        array_agg(
            cgm.ref_requests_in_record_id_group_member
            order by cgm.ref_requests_in_record_id_group_member
        )
    into
        v_present
from
    public.chat_groups_members cgm
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id;

if v_present is null then
        raise exception
            'Chat Group % has no members.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 6. BUILD REQUEST PATHS FOR OWNER + ALL MEMBERS
--
-- IMPORTANT:
--
-- We do NOT call:
--
--     chat_groups_requests_hierarchy_all_modules()
--
-- because that function calculates the complete request hierarchy.
--
-- Instead, this recursive CTE starts from only:
--
--     owner + chat group members
--
-- and walks upward:
--
--     request
--         ↓
--     immediate parent
--         ↓
--     parent
--         ↓
--     root
--
-- Each seed request gets its own full_path.
------------------------------------------------------------------

    drop table if exists pg_temp.tmp_chat_group_request_paths;

create temp table tmp_chat_group_request_paths
    on
commit drop
    as
    with recursive group_requests as
    (
    ------------------------------------------------------------------
    -- OWNER + ALL MEMBERS
    ------------------------------------------------------------------
    select
        distinct
            x.request_id
    from
        (
            select
                v_owner as request_id
        union all
            select
                cgm.ref_requests_in_record_id_group_member
            from
                public.chat_groups_members cgm
            where
                cgm.ref_chat_groups_in_record_id = p_chat_group_id
        ) x
    where
        x.request_id is not null
)
,

    request_paths as
    (
    ------------------------------------------------------------------
    -- START FROM OWNER + MEMBERS
    ------------------------------------------------------------------
    select
            gr.request_id as seed_request_id
        ,

            r.in_record_id::bigint as request_id
        ,

            r.ref_requests_in_record_id_immediate_parent::bigint
                as parent_id
        ,

            array[
                r.in_record_id::bigint
            ] as path
    from
        group_requests gr
    join public.requests r
          on
        r.in_record_id = gr.request_id
union all
    ------------------------------------------------------------------
    -- WALK UP THE REQUEST HIERARCHY
    ------------------------------------------------------------------
    select
            rp.seed_request_id
        ,

            parent.in_record_id::bigint as request_id
        ,

            parent.ref_requests_in_record_id_immediate_parent::bigint
                as parent_id
        ,

            parent.in_record_id::bigint || rp.path as path
    from
        request_paths rp
    join public.requests parent
          on
        parent.in_record_id = rp.parent_id
        ------------------------------------------------------------------
        -- PREVENT CIRCULAR RELATIONSHIPS
        ------------------------------------------------------------------
    where
        not parent.in_record_id = any(rp.path)
)
,

    completed_paths as
    (
    ------------------------------------------------------------------
    -- ONLY ACCEPT A PATH THAT REACHES A ROOT.
    --
    -- This prevents an orphaned request chain from being treated
    -- as a valid hierarchy path.
    ------------------------------------------------------------------
    select
        distinct on
        (seed_request_id)
            seed_request_id as request_id
        ,
            path as full_path
    from
        request_paths
    where
        parent_id is null
    order by
            seed_request_id
        ,
            cardinality(path) desc
)

    select
        request_id
    ,
        full_path
from
    completed_paths;
------------------------------------------------------------------
-- INDEX TEMPORARY PATH TABLE
--
-- Member path lookups now become simple indexed lookups instead
-- of executing the entire hierarchy calculation.
------------------------------------------------------------------
    create unique index tmp_chat_group_request_paths_pk
        on
pg_temp.tmp_chat_group_request_paths(request_id);
------------------------------------------------------------------
-- 7. FETCH OWNER FULL PATH
------------------------------------------------------------------
    select
        t.full_path
    into
        v_owner_path
from
    pg_temp.tmp_chat_group_request_paths t
where
    t.request_id = v_owner;

if v_owner_path is null then
        raise exception
            'Chat Group % invalid. Unable to determine hierarchy path for owner %.'
,
            p_chat_group_id
,
            v_owner
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 8. VALIDATE EACH MEMBER
------------------------------------------------------------------
    for v_member_id in

        select
            cgm.ref_requests_in_record_id_group_member
from
    public.chat_groups_members cgm
where
    cgm.ref_chat_groups_in_record_id = p_chat_group_id

    loop
    ------------------------------------------------------------------
    -- 8A. FETCH MEMBER FULL PATH
    --
    -- IMPORTANT:
    --
    -- This is now an indexed lookup against the temporary table.
    --
    -- No call to:
    --
    --     chat_groups_requests_hierarchy_all_modules()
    --
    ------------------------------------------------------------------
        select
            t.full_path
        into
            v_member_path
from
    pg_temp.tmp_chat_group_request_paths t
where
    t.request_id = v_member_id;

if v_member_path is null then
            raise exception
                'Chat Group % invalid. Cannot determine hierarchy path for member %.'
,
                p_chat_group_id
,
                v_member_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 8B. FIND LOWEST COMMON ANCESTOR
------------------------------------------------------------------
        select
            o.x
        into
            v_lca
from
    unnest(v_owner_path)
             with ordinality as o(x, o_ord)
join unnest(v_member_path)
             with ordinality as m(x, m_ord)

          on
    o.x = m.x
order by
            o.o_ord desc
limit 1;
------------------------------------------------------------------
-- 8C. NO LINEAGE CONNECTION
------------------------------------------------------------------
        if v_lca is null then
            raise exception
                'Chat Group % invalid. No lineage connection between owner % and member %.'
,
                p_chat_group_id
,
                v_owner
,
                v_member_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 8D. BUILD REQUIRED LINEAGE
--
-- Example:
--
-- R1
-- └── R2
--     └── R3
--         └── R4
--
-- Owner  = R1
-- Member = R4
--
-- Required:
-- R1, R2, R3, R4
------------------------------------------------------------------
        select
            array_agg(
                distinct x
                order by x
            )
        into
            v_required
from
        (
        ------------------------------------------------------------------
        -- OWNER → LCA
        ------------------------------------------------------------------
        select
                o.x
        from
            unnest(v_owner_path)
                 with ordinality as o(x, o_ord)
        where
            o.o_ord >= array_position(
                v_owner_path,
                v_lca
            )
    union all
        ------------------------------------------------------------------
        -- LCA → MEMBER
        ------------------------------------------------------------------
        select
                m.x
        from
            unnest(v_member_path)
                 with ordinality as m(x, m_ord)
        where
            m.m_ord >= array_position(
                v_member_path,
                v_lca
            )
    ) s;
------------------------------------------------------------------
-- 8E. FIND MISSING LINEAGE MEMBERS
------------------------------------------------------------------
        select
            array_agg(
                x
                order by x
            )
        into
            v_missing
from
    unnest(v_required) as x
where
    not (
        x = any(v_present)
    );
------------------------------------------------------------------
-- 8F. REJECT MISSING INTERMEDIATE MEMBERS
------------------------------------------------------------------
        if v_missing is not null then

            raise exception
                'Chat Group % invalid. Missing mandatory lineage members % between owner % and member %.'
,
                p_chat_group_id
,
                v_missing
,
                v_owner
,
                v_member_id
    using ERRCODE = 'P0001';
end if;
end loop;
------------------------------------------------------------------
-- 9. SUCCESS
------------------------------------------------------------------
    return;
end;

$function$
;
