-- DROP FUNCTION public.chat_groups_002_update_chat_group_members_validate_hierarchy(int8, jsonb, _int8, text);

CREATE OR REPLACE FUNCTION public.chat_groups_002_update_chat_group_members_validate_hierarchy(p_owner_request_id bigint, p_added_requests jsonb, p_final_members bigint[], p_stage text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare
    v_owner_path BIGINT[];

v_member_path BIGINT[];

v_required BIGINT[];

v_missing BIGINT[];

v_lca BIGINT;

v_request_id BIGINT;

v_item JSONB;

begin
    if p_stage not in (
    'root', 'intermediary'
) then
        raise exception
            'Invalid hierarchy validation stage: %.'
, p_stage
    using ERRCODE = 'P0001';
end if;
-- Common Rule 11 / Rule 6 input validation
    if p_owner_request_id is null
or p_owner_request_id <= 0
or p_added_requests is null
or jsonb_typeof(p_added_requests) <> 'array'
    then
        if p_stage = 'root' then
            raise exception
                'Invalid input for Rule 11 validation.'
    using ERRCODE = 'P0001';
else
            raise exception
                'Invalid input for intermediary validation.'
    using ERRCODE = 'P0001';
end if;
end if;

if p_stage = 'root' then
-- Original Rule 11: resolve owner hierarchy
        select
    h.full_path
          into
    v_owner_path
from
    public.chat_groups_requests_hierarchy_all_modules_v4(p_owner_request_id) h
limit 1;

if v_owner_path is null
or cardinality(v_owner_path) = 0 then
            raise exception
                'Owner hierarchy could not be resolved for request %.'
,
                p_owner_request_id
    using ERRCODE = 'P0001';
end if;
-- Original Rule 11: validate each added request
        for v_item in
            select
    value
from
    jsonb_array_elements(p_added_requests)
        loop
            if jsonb_typeof(v_item) <> 'object'
    or coalesce(v_item ->> 'requestId', '') !~ '^[0-9]+$'
            then
                raise exception
                    'Each added request must contain a numeric requestId.'
        using ERRCODE = 'P0001';
end if;

v_request_id := (
    v_item ->> 'requestId'
)::BIGINT;

if v_request_id <= 0 then
                raise exception
                    'Added request ID must be positive.'
    using ERRCODE = 'P0001';
end if;

select
    h.full_path
              into
    v_member_path
from
    public.chat_groups_requests_hierarchy_all_modules_v4(v_request_id) h
limit 1;

if v_member_path is null
or cardinality(v_member_path) = 0 then
                raise exception
                    'Hierarchy not found for added request %.'
,
                    v_request_id
    using ERRCODE = 'P0001';
end if;

if v_member_path[1] is distinct
from
v_owner_path[1] then
                raise exception
                    'Rule 11 failed: Request % does not belong to the owner root hierarchy.'
,
                    v_request_id
    using ERRCODE = 'P0001';
end if;
end loop;

raise notice
            'Rule 11 passed: Added requests belong to the owner root hierarchy.';
else
-- Original Rule 6 additional input validation
        if p_final_members is null then
            raise exception
                'Invalid input for intermediary validation.'
    using ERRCODE = 'P0001';
end if;
-- Original Rule 6: resolve owner hierarchy
        select
    h.full_path
          into
    v_owner_path
from
    public.chat_groups_requests_hierarchy_all_modules_v4(p_owner_request_id) h
limit 1;

if v_owner_path is null
or cardinality(v_owner_path) = 0 then
            raise exception
                'Owner hierarchy could not be resolved for request %.'
,
                p_owner_request_id
    using ERRCODE = 'P0001';
end if;

for v_item in
            select
    value
from
    jsonb_array_elements(p_added_requests)
        loop
            if jsonb_typeof(v_item) <> 'object'
    or coalesce(v_item ->> 'requestId', '') !~ '^[0-9]+$'
            then
                raise exception
                    'Each added request must contain a numeric requestId.'
        using ERRCODE = 'P0001';
end if;

v_request_id := (
    v_item ->> 'requestId'
)::BIGINT;

if v_request_id <= 0 then
                raise exception
                    'Added request ID must be positive.'
    using ERRCODE = 'P0001';
end if;

select
    h.full_path
              into
    v_member_path
from
    public.chat_groups_requests_hierarchy_all_modules_v4(v_request_id) h
limit 1;

if v_member_path is null
or cardinality(v_member_path) = 0 then
                raise exception
                    'Hierarchy not found for request %.'
,
                    v_request_id
    using ERRCODE = 'P0001';
end if;

select
    o.x
              into
    v_lca
from
    unnest(v_owner_path)
                   with ordinality as o(x, ord)
where
    o.x = any(v_member_path)
order by
    o.ord desc
limit 1;

if v_lca is null then
                raise exception
                    'No common hierarchy found for request %.'
,
                    v_request_id
    using ERRCODE = 'P0001';
end if;

select
    array_agg(distinct lineage.request_id)
              into
    v_required
from
    (
        select
            o.x as request_id
        from
            unnest(v_owner_path)
                         with ordinality as o(x, ord)
        where
            o.ord >= array_position(v_owner_path, v_lca)
    union all
        select
            m.x as request_id
        from
            unnest(v_member_path)
                         with ordinality as m(x, ord)
        where
            m.ord >= array_position(v_member_path, v_lca)
    ) lineage;

select
    array_agg(u.request_id)
              into
    v_missing
from
    unnest(v_required) as u(request_id)
where
    not (
        u.request_id = any(p_final_members)
    );

if v_missing is not null then
                raise exception
                    'Required intermediary requests % are missing for added request %.'
,
                    v_missing
, v_request_id
    using ERRCODE = 'P0001';
end if;
end loop;

raise notice 'Rule 6 validation passed.';
end if;
end;

$function$
;
