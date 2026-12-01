-- DROP FUNCTION public.chat_groups_002_update_chat_group_members_validate_member_chang(jsonb, jsonb);

CREATE OR REPLACE FUNCTION public.chat_groups_002_update_chat_group_members_validate_member_chang(p_added_requests jsonb, p_removed_requests jsonb)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
begin
------------------------------------------------------------------
-- Original add_remove: validate input arrays
------------------------------------------------------------------
    if p_added_requests is null
or jsonb_typeof(p_added_requests) <> 'array'
    then
        raise exception
            'addedRequests must be a JSON array.'
    using ERRCODE = 'P0001';
end if;

if p_removed_requests is null
or jsonb_typeof(p_removed_requests) <> 'array'
    then
        raise exception
            'removedRequests must be a JSON array.'
    using ERRCODE = 'P0001';
end if;

if jsonb_array_length(p_added_requests) = 0
and jsonb_array_length(p_removed_requests) = 0
    then
        raise exception
            'At least one ADD or REMOVE request is required.'
    using ERRCODE = 'P0001';
end if;

raise notice
        'Rule passed: ADD/REMOVE request structure is valid.';
------------------------------------------------------------------
-- Original distinct_requests: validate arrays
------------------------------------------------------------------
    if p_added_requests is null
or jsonb_typeof(p_added_requests) <> 'array'
or p_removed_requests is null
or jsonb_typeof(p_removed_requests) <> 'array'
    then
        raise exception
            'Added and removed requests must be JSON arrays.'
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- Validate request IDs in ADD list
------------------------------------------------------------------
    if exists (
    select
        1
    from
        jsonb_array_elements(p_added_requests) as x(item)
    where
        jsonb_typeof(x.item) <> 'object'
            or coalesce(x.item ->> 'requestId', '')
              !~ '^[0-9]+$'
) then
        raise exception
            'Each added request must contain a numeric requestId.'
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- Validate request IDs in REMOVE list
------------------------------------------------------------------
    if exists (
    select
        1
    from
        jsonb_array_elements(p_removed_requests) as x(item)
    where
        jsonb_typeof(x.item) <> 'object'
            or coalesce(x.item ->> 'requestId', '')
              !~ '^[0-9]+$'
) then
        raise exception
            'Each removed request must contain a numeric requestId.'
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- Rule 10: no duplicates within ADD list
------------------------------------------------------------------
    if exists (
    select
        1
    from
        jsonb_array_elements(p_added_requests) as x(item)
    group by
        x.item ->> 'requestId'
    having
        COUNT(*) > 1
) then
        raise exception
            'Duplicate requestId found in addedRequests.'
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- Rule 10: no duplicates within REMOVE list
------------------------------------------------------------------
    if exists (
    select
        1
    from
        jsonb_array_elements(p_removed_requests) as x(item)
    group by
        x.item ->> 'requestId'
    having
        COUNT(*) > 1
) then
        raise exception
            'Duplicate requestId found in removedRequests.'
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- Rule 10: same request cannot be added and removed
------------------------------------------------------------------
    if exists (
    select
        1
    from
        jsonb_array_elements(p_added_requests) as a(item)
    inner join jsonb_array_elements(p_removed_requests) as r(item)
            on
        (
            a.item ->> 'requestId'
        )::BIGINT =
               (
            r.item ->> 'requestId'
        )::BIGINT
) then
        raise exception
            'The same requestId cannot appear in both addedRequests and removedRequests.'
    using ERRCODE = 'P0001';
end if;

raise notice
        'Rule 10 passed: Request IDs are distinct within and across both lists.';
end;

$function$
;
