-- DROP FUNCTION public.chat_groups_requests_hierarchy_all_modules_v4(int8);

CREATE OR REPLACE FUNCTION public.chat_groups_requests_hierarchy_all_modules_v4(p_request_id bigint)
 RETURNS TABLE(request_id bigint, immediate_parent bigint, root_parent bigint, module text, level integer, full_path bigint[], all_parents bigint[], immediate_children bigint[], all_children bigint[], all_related bigint[])
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET row_security TO 'off'
 SET enable_mergejoin TO 'off'
AS $function$

with
----------------------------------------------------------------
-- STEP 1: WALK UP to find the root
--
-- Start at p_request_id, follow immediate_parent upward
-- until we hit a node with no parent (the root).
----------------------------------------------------------------
    recursive walk_up as (
    select
            r.in_record_id::BIGINT as request_id
        ,
            r.ref_requests_in_record_id_immediate_parent::BIGINT as parent_id
        ,
            coalesce(
                r.gen_root_in_record_id::BIGINT,
                r.in_record_id::BIGINT
            ) as root_parent
        ,
            r.module::TEXT as module
    from
        public.requests r
    where
        r.in_record_id = p_request_id
union all
    select
            r.in_record_id::BIGINT
        ,
            r.ref_requests_in_record_id_immediate_parent::BIGINT
        ,
            coalesce(r.gen_root_in_record_id::BIGINT, r.in_record_id::BIGINT)
        ,
            r.module::TEXT
    from
        public.requests r
    join walk_up w on
        r.in_record_id = w.parent_id
)
,
----------------------------------------------------------------
-- STEP 2: IDENTIFY THE ROOT
----------------------------------------------------------------
root as (
    select
        request_id as root_id
    from
        walk_up
    where
        parent_id is null
    limit 1
)
,
----------------------------------------------------------------
-- STEP 3: WALK DOWN the full subtree from root
--
-- Now we have the root, traverse the entire family tree downward.
-- This is the same recursive pattern as before but scoped to
-- one tree, not all 19,010 rows.
----------------------------------------------------------------
request_tree as (
    select
            r.in_record_id::BIGINT as request_id
        ,
            null::BIGINT as parent_id
        ,
            coalesce(
                r.gen_root_in_record_id::BIGINT,
                r.in_record_id::BIGINT
            ) as root_parent
        ,
            r.module::TEXT as module
        ,
            1 as level
        ,
            array[r.in_record_id::BIGINT] as path
    from
        public.requests r
    join root on
        r.in_record_id = root.root_id
union all
    select
            child.in_record_id::BIGINT
        ,
            child.ref_requests_in_record_id_immediate_parent::BIGINT
        ,
            coalesce(child.gen_root_in_record_id::BIGINT, rt.root_parent)
        ,
            child.module::TEXT
        ,
            rt.level + 1
        ,
            rt.path || child.in_record_id::BIGINT
    from
        request_tree rt
    join public.requests child
          on
        child.ref_requests_in_record_id_immediate_parent = rt.request_id
    where
        not child.in_record_id = any(rt.path)
)
,
----------------------------------------------------------------
-- STEP 4: IMMEDIATE CHILDREN
----------------------------------------------------------------
children_agg as (
    select
            parent_id
        ,
            array_agg(request_id order by request_id)::BIGINT[] as immediate_children
    from
        request_tree
    where
        parent_id is not null
    group by
        parent_id
)
,
----------------------------------------------------------------
-- STEP 5: ALL DESCENDANTS (v2 path expansion)
----------------------------------------------------------------
descendants_agg as (
    select
            ancestor.ancestor_id as request_id
        ,
            array_agg(
                rt.request_id
                order by rt.level, rt.request_id
            )::BIGINT[] as all_children
    from
        request_tree rt
    cross join lateral (
            select
                rt.path[pos] as ancestor_id
            from
                generate_subscripts(rt.path, 1) as pos
            where
                pos < cardinality(rt.path)
        ) ancestor
    group by
        ancestor.ancestor_id
)
----------------------------------------------------------------
-- FINAL: return only the requested node's row
--
-- The full tree is built but we return only p_request_id.
-- Remove the final WHERE to return the entire family tree.
----------------------------------------------------------------
select
    t.request_id
    ,
    t.parent_id as immediate_parent
    ,
    t.root_parent
    ,
    t.module
    ,
    t.level
    ,
    t.path as full_path
    ,
    case
        when cardinality(t.path) > 1
        then t.path[1:cardinality(t.path) - 1]
        else array[]::BIGINT[]
    end as all_parents
    ,
    coalesce(ca.immediate_children, array[]::BIGINT[]) as immediate_children
    ,
    coalesce(da.all_children, array[]::BIGINT[]) as all_children
    ,
    array(
        select distinct x from unnest(
            case
                when cardinality(t.path) > 1
                then t.path[1:cardinality(t.path) - 1]
                else array[]::BIGINT[]
            end
            || coalesce(da.all_children, array[]::BIGINT[])
        ) u(x)
        order by x
    )::BIGINT[] as all_related
from
    request_tree t
left join children_agg ca on
    ca.parent_id = t.request_id
left join descendants_agg da on
    da.request_id = t.request_id
    -- Remove this line to return the entire family tree instead of just the target node
where
    t.request_id = p_request_id
order by
    t.root_parent
    , t.level
    , t.path;

$function$
;
