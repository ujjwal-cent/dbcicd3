-- DROP FUNCTION public.chat_groups_requests_hierarchy_all_modules();

CREATE OR REPLACE FUNCTION public.chat_groups_requests_hierarchy_all_modules()
 RETURNS TABLE(request_id bigint, immediate_parent bigint, root_parent bigint, module text, level integer, full_path bigint[], all_parents bigint[], immediate_children bigint[], all_children bigint[], all_related bigint[])
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET row_security TO 'off'
AS $function$

with recursive request_tree as
(
    ------------------------------------------------------------------
    -- ROOT REQUESTS
    --
    -- immediate_parent IS NULL identifies the starting/root node.
    --
    -- gen_root_in_record_id is retained as the canonical root ID.
    ------------------------------------------------------------------
    select
        r.in_record_id::bigint as request_id
        ,

        null::bigint as parent_id
        ,

        coalesce(
            r.gen_root_in_record_id::bigint,
            r.in_record_id::bigint
        ) as root_parent
        ,

        r.module::text as module
        ,

        1 as level
        ,

        array[
            r.in_record_id::bigint
        ] as path
    from
        public.requests r
    where
        r.ref_requests_in_record_id_immediate_parent is null
union all
    ------------------------------------------------------------------
    -- CHILD REQUESTS
    ------------------------------------------------------------------
    select
        child.in_record_id::bigint as request_id
        ,

        child.ref_requests_in_record_id_immediate_parent::bigint
            as parent_id
        ,

        coalesce(
            child.gen_root_in_record_id::bigint,
            rt.root_parent
        ) as root_parent
        ,

        child.module::text as module
        ,

        rt.level + 1 as level
        ,

        rt.path || child.in_record_id::bigint as path
    from
        request_tree rt
    join public.requests child
      on
        child.ref_requests_in_record_id_immediate_parent
         = rt.request_id
        ------------------------------------------------------------------
        -- Prevent circular relationships
        ------------------------------------------------------------------
    where
        not child.in_record_id = any(rt.path)
)
,
----------------------------------------------------------------------
-- IMMEDIATE CHILDREN
----------------------------------------------------------------------
children_agg as
(
    select
        parent_id
        ,

        array_agg(
            request_id
            order by request_id
        )::bigint[] as immediate_children
    from
        request_tree
    where
        parent_id is not null
    group by
        parent_id
)
,
----------------------------------------------------------------------
-- ALL DESCENDANTS
----------------------------------------------------------------------
descendants_agg as
(
    select
        parent.request_id
        ,

        array_agg(
            child.request_id
            order by
                child.level,
                child.request_id
        )::bigint[] as all_children
    from
        request_tree parent
    join request_tree child
      on
        child.root_parent = parent.root_parent
        and parent.request_id = any(child.path)
            and child.request_id <> parent.request_id
        group by
            parent.request_id
)
----------------------------------------------------------------------
-- FINAL RESULT
----------------------------------------------------------------------
select
    ------------------------------------------------------------------
    -- REQUEST
    ------------------------------------------------------------------
    t.request_id
    ,
    ------------------------------------------------------------------
    -- IMMEDIATE PARENT
    ------------------------------------------------------------------
    t.parent_id as immediate_parent
    ,
    ------------------------------------------------------------------
    -- ROOT PARENT
    ------------------------------------------------------------------
    t.root_parent
    ,
    ------------------------------------------------------------------
    -- MODULE
    ------------------------------------------------------------------
    t.module
    ,
    ------------------------------------------------------------------
    -- LEVEL
    ------------------------------------------------------------------
    t.level
    ,
    ------------------------------------------------------------------
    -- FULL PATH
    ------------------------------------------------------------------
    t.path as full_path
    ,
    ------------------------------------------------------------------
    -- ALL PARENTS
    ------------------------------------------------------------------
    case
        when cardinality(t.path) > 1
        then t.path[1:cardinality(t.path) - 1]
        else array[]::bigint[]
    end as all_parents
    ,
    ------------------------------------------------------------------
    -- IMMEDIATE CHILDREN
    ------------------------------------------------------------------
    coalesce(
        ca.immediate_children,
        array[]::bigint[]
    ) as immediate_children
    ,
    ------------------------------------------------------------------
    -- ALL CHILDREN
    ------------------------------------------------------------------
    coalesce(
        da.all_children,
        array[]::bigint[]
    ) as all_children
    ,
    ------------------------------------------------------------------
    -- ALL RELATED
    --
    -- All parents + all descendants.
    -- Current request excluded.
    ------------------------------------------------------------------
    array
    (
        select
            distinct x
        from
            unnest
        (
                case
                    when cardinality(t.path) > 1
                then t.path[1:cardinality(t.path) - 1]
                    else array[]::bigint[]
                end
            ||
            coalesce(
                da.all_children,
                array[]::bigint[]
            )
            ) as u(x)
        order by
            x
    )::bigint[] as all_related
from
    request_tree t
left join children_agg ca
    on
    ca.parent_id = t.request_id
left join descendants_agg da
    on
    da.request_id = t.request_id
order by
    t.root_parent
    ,
    t.level
    ,
    t.path;

$function$
;
