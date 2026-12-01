-- DROP FUNCTION public.chat_groups_002_update_chat_group_members_validate_membership_r(int8, jsonb, jsonb, text);

CREATE OR REPLACE FUNCTION public.chat_groups_002_update_chat_group_members_validate_membership_r(p_chat_group_id bigint, p_added_requests jsonb, p_removed_requests jsonb, p_stage text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare
    v_item JSONB;

v_request_id BIGINT;

begin

    if p_stage not in (
    'membership', 'open_actionable'
) then
        raise exception
            'Invalid membership validation stage: %.'
, p_stage
    using ERRCODE = 'P0001';
end if;

if p_chat_group_id is null
or p_chat_group_id <= 0 then
        raise exception
            'A valid Chat Group ID is required.'
    using ERRCODE = 'P0001';
end if;
--------------------------------------------------------------------
-- RULE 9: MEMBERSHIP VALIDATION
--------------------------------------------------------------------

    if p_stage = 'membership' then
-- Validate ADD membership
        for v_item in
            select
    value
from
    jsonb_array_elements(p_added_requests)
        loop
            if coalesce(v_item ->> 'requestId', '') !~ '^[0-9]+$' then
                raise exception
                    'Each added request must contain a numeric requestId.'
        using ERRCODE = 'P0001';
end if;

v_request_id := (
    v_item ->> 'requestId'
)::BIGINT;

if exists (
    select
        1
    from
        public.chat_groups_members cgm
    where
        cgm.ref_chat_groups_in_record_id = p_chat_group_id
        and cgm.ref_requests_in_record_id_group_member = v_request_id
        and cgm.is_active is true
) then
                raise exception
                    'Request % is already an active member of Chat Group %.'
,
                    v_request_id
,
                    p_chat_group_id
    using ERRCODE = 'P0001';
end if;
end loop;
-- Validate REMOVE membership
        for v_item in
            select
    value
from
    jsonb_array_elements(p_removed_requests)
        loop
            if coalesce(v_item ->> 'requestId', '') !~ '^[0-9]+$' then
                raise exception
                    'Each removed request must contain a numeric requestId.'
        using ERRCODE = 'P0001';
end if;

v_request_id := (
    v_item ->> 'requestId'
)::BIGINT;

if not exists (
    select
        1
    from
        public.chat_groups_members cgm
    where
        cgm.ref_chat_groups_in_record_id = p_chat_group_id
        and cgm.ref_requests_in_record_id_group_member = v_request_id
        and cgm.is_active is true
) then
                raise exception
                    'Request % is not an active member of Chat Group % and cannot be removed.'
,
                    v_request_id
,
                    p_chat_group_id
    using ERRCODE = 'P0001';
end if;
end loop;

raise notice
            'Rule 9 passed: ADD/REMOVE membership validation succeeded.';
--------------------------------------------------------------------
-- RULE 12: GROUP-WISE ACTIONABLE AND STEP VALIDATION
--------------------------------------------------------------------

    elsif p_stage = 'open_actionable' then

        if p_removed_requests is null
or jsonb_typeof(p_removed_requests) <> 'array'
        then
            raise exception
                'removedRequests must be a JSON array.'
    using ERRCODE = 'P0001';
end if;

for v_item in
            select
    value
from
    jsonb_array_elements(p_removed_requests)
        loop

            if coalesce(v_item ->> 'requestId', '') !~ '^[0-9]+$' then
                raise exception
                    'Each removed request must contain a numeric requestId.'
        using ERRCODE = 'P0001';
end if;

v_request_id := (
    v_item ->> 'requestId'
)::BIGINT;
----------------------------------------------------------------
-- RULE 12A: CHILD STEP VALIDATION
--
-- Group ID is extracted from step_metadata.
-- Only the selected Chat Group is considered.
--
-- Complete / Discard = ALLOW
-- Any other status, including NULL = BLOCK
----------------------------------------------------------------

            if exists (
    select
        1
    from
        public.actionables a
    join public.actionables_steps s
                    on
        s.ref_actionables_in_record_id = a.in_record_id
    where
        s.ref_requests_in_record_id_assigned_to = v_request_id
        -- Extract Chat Group ID from step_metadata.
        -- Recursive search allows selectedChatGroup to be
        -- nested under different actionable metadata objects.
        and exists (
            select
                1
            from
                public.actionables_steps gm
            where
                gm.ref_actionables_in_record_id = a.in_record_id
                and (
                            jsonb_path_query_first(
                                gm.step_metadata,
                                '$.**.selectedChatGroup.chatGroupId'
                            ) #>> '{}'
                ) = p_chat_group_id::TEXT
        )
        -- Only Complete and Discard are allowed.
            and coalesce(s.status, '') not in (
                'Complete', 'Discard'
            )
)
            then
                raise exception
                    'Request % cannot be removed while a related actionable step is not Complete or Discard in Chat Group %.'
,
                    v_request_id
,
                    p_chat_group_id
    using ERRCODE = 'P0001';
end if;
----------------------------------------------------------------
-- RULE 12B: PARENT ACTIONABLE VALIDATION
--
-- Parent status is checked only when no child step is
-- assigned to this request in the selected Chat Group.
--
-- Complete / Discard = ALLOW
-- Any other status, including NULL = BLOCK
----------------------------------------------------------------

            if exists (
    select
        1
    from
        public.actionables a
    where
        (
                    a.request_subject = v_request_id
                or a.actionables_assigned_to = v_request_id
        )
        -- Identify the selected group through child step metadata.
        and exists (
            select
                1
            from
                public.actionables_steps gm
            where
                gm.ref_actionables_in_record_id = a.in_record_id
                and (
                            jsonb_path_query_first(
                                gm.step_metadata,
                                '$.**.selectedChatGroup.chatGroupId'
                            ) #>> '{}'
                ) = p_chat_group_id::TEXT
        )
        -- Parent status is checked only if no relevant
        -- child step exists for this request and group.
            and not exists (
                select
                    1
                from
                    public.actionables_steps s
                where
                    s.ref_actionables_in_record_id = a.in_record_id
                    and s.ref_requests_in_record_id_assigned_to = v_request_id
                    and exists (
                        select
                            1
                        from
                            public.actionables_steps gm
                        where
                            gm.ref_actionables_in_record_id = a.in_record_id
                            and (
                                  jsonb_path_query_first(
                                      gm.step_metadata,
                                      '$.**.selectedChatGroup.chatGroupId'
                                  ) #>> '{}'
                            ) = p_chat_group_id::TEXT
                    )
            )
            -- Only Complete and Discard are allowed.
                and coalesce(a.actionable_status, '') not in (
                    'Complete', 'Discard'
                )
)
            then
                raise exception
                    'Request % cannot be removed while a related actionable is not Complete or Discard in Chat Group %.'
,
                    v_request_id
,
                    p_chat_group_id
    using ERRCODE = 'P0001';
end if;
end loop;

raise notice
            ' All relevant actionables and steps are Complete or Discard for Chat Group %.'
,
            p_chat_group_id;
end if;
end;

$function$
;
