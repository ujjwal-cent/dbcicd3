-- DROP FUNCTION public.chat_groups_002_update_chat_group_members_wrapper(int8, int8, int8, jsonb);

CREATE OR REPLACE FUNCTION public.chat_groups_002_update_chat_group_members_wrapper(p_actionable_step_id bigint, p_request_id bigint, p_chat_group_id bigint, p_step_metadata jsonb)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare
    v_step_metadata JSONB;

v_update_metadata JSONB;

v_added_requests JSONB;

v_removed_requests JSONB;

v_owner_request_id BIGINT;

v_final_members BIGINT[];

begin
-- 1. Validate input
    if p_actionable_step_id is null
or p_actionable_step_id <= 0
or p_request_id is null
or p_request_id <= 0
or p_chat_group_id is null
or p_chat_group_id <= 0
    then
        raise exception
            'Valid Actionable Step ID, Request ID and Chat Group ID are required.'
    using ERRCODE = 'P0001';
end if;
-- 2. Resolve step metadata (inlined completed_step logic)
    if p_step_metadata is not null then
        v_step_metadata := p_step_metadata;
else
        select
    s.step_metadata
        into
    v_step_metadata
from
    public.actionables_steps as s
where
    s.in_record_id = p_actionable_step_id
    and s.step_no = 1
    and s.status::TEXT = 'Complete';

if not found then
            raise exception
                'Completed Step 1 was not found for Actionable Step %.'
,
                p_actionable_step_id
    using ERRCODE = 'P0001';
end if;
end if;
-- 3. Extract and validate update metadata
    if v_step_metadata is null then
        raise exception
            'Step metadata is required.'
    using ERRCODE = 'P0001';
end if;

v_update_metadata :=
        v_step_metadata #> '{metadata,UpdateRequestMemberMetaData}';

if v_update_metadata is null
or jsonb_typeof(v_update_metadata) <> 'object'
    then
        raise exception
            'UpdateRequestMemberMetaData must be a JSON object.'
    using ERRCODE = 'P0001';
end if;

if (
    v_update_metadata #>> '{selectedChatGroup,chatGroupId}'
)
        is distinct
from
p_chat_group_id::TEXT
    then
        raise exception
            'Selected Chat Group does not match supplied Chat Group ID.'
    using ERRCODE = 'P0001';
end if;

v_added_requests := v_update_metadata -> 'addedRequests';

v_removed_requests := v_update_metadata -> 'removedRequests';
-- Combined Function 1: Active group + active actor
    perform
        public.chat_groups_002_update_chat_group_members_validate_group_actor(
            p_chat_group_id
    ,
            p_request_id
);
-- Combined Function 2: Array structure + distinct request IDs
    perform
        public.chat_groups_002_update_chat_group_members_validate_member_changes(
            v_added_requests
    ,
            v_removed_requests
);
-- Rule 3: Actor cannot add/remove themselves
    if exists (
    select
        1
    from
        jsonb_array_elements(v_added_requests) as x(item)
    where
        (
            x.item ->> 'requestId'
        )::BIGINT = p_request_id
)
or exists (
    select
        1
    from
        jsonb_array_elements(v_removed_requests) as x(item)
    where
        (
            x.item ->> 'requestId'
        )::BIGINT = p_request_id
)
    then
        raise exception
            'The request performing this actionable cannot add or remove itself.'
    using ERRCODE = 'P0001';
end if;
-- Combined Function 3, Stage 1: Membership validation
    perform
        public.chat_groups_002_update_chat_group_members_validate_membership_r(
            p_chat_group_id
    ,
            v_added_requests
    ,
            v_removed_requests
    ,
            'membership'
);
-- Resolve active group owner
    select
    cg.ref_requests_in_record_id_chat_group_owner
    into
    v_owner_request_id
from
    public.chat_groups as cg
where
    cg.in_record_id = p_chat_group_id
    and cg.status = 'Active';

if not found
or v_owner_request_id is null then
        raise exception
            'Active Chat Group or its owner could not be resolved.'
    using ERRCODE = 'P0001';
end if;
-- Combined Function 4, Stage 1: Root hierarchy validation
    perform
        public.chat_groups_002_update_chat_group_members_validate_hierarchy(
            v_owner_request_id
    ,
            v_added_requests
    ,
            null::BIGINT[]
    ,
            'root'
);
-- Rule 2: Owner cannot be removed
    if exists (
    select
        1
    from
        jsonb_array_elements(v_removed_requests) as x(item)
    where
        (
            x.item ->> 'requestId'
        )::BIGINT = v_owner_request_id
)
    then
        raise exception
            'The Chat Group owner cannot be removed.'
    using ERRCODE = 'P0001';
end if;
-- Combined Function 3, Stage 2: Open actionable validation
    perform
        public.chat_groups_002_update_chat_group_members_validate_membership_r(
            p_chat_group_id
    ,
            v_added_requests
    ,
            v_removed_requests
    ,
            'open_actionable'
);
-- Calculate proposed final members
    select
    coalesce(
               array_agg(distinct q.request_id order by q.request_id),
               array[]::BIGINT[]
           )
    into
    v_final_members
from
    (
        select
            cgm.ref_requests_in_record_id_group_member as request_id
        from
            public.chat_groups_members as cgm
        where
            cgm.ref_chat_groups_in_record_id = p_chat_group_id
            and cgm.is_active is true
            and not exists (
                select
                    1
                from
                    jsonb_array_elements(v_removed_requests) as r(item)
                where
                    (
                        r.item ->> 'requestId'
                    )::BIGINT =
                    cgm.ref_requests_in_record_id_group_member
            )
    union all
        select
            (
                a.item ->> 'requestId'
            )::BIGINT
        from
            jsonb_array_elements(v_added_requests) as a(item)
    ) as q;
-- Combined Function 4, Stage 2: Intermediary hierarchy validation
    perform
        public.chat_groups_002_update_chat_group_members_validate_hierarchy(
            v_owner_request_id
    ,
            v_added_requests
    ,
            v_final_members
    ,
            'intermediary'
);

raise notice
        'Wrapper validation passed for Chat Group %, actor request %.'
,
        p_chat_group_id
,
        p_request_id;
end;

$function$
;
