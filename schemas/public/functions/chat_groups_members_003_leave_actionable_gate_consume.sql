-- DROP FUNCTION public.chat_groups_members_003_leave_actionable_gate_consume();

CREATE OR REPLACE FUNCTION public.chat_groups_members_003_leave_actionable_gate_consume()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
-- Authorization
v_actionable_id public.record_id;

v_step_id public.record_id;

v_step_no INTEGER;

v_completed_by public.record_id;

v_completed_at TIMESTAMPTZ;

v_step_metadata JSONB;
-- Row
v_request_id BIGINT;

v_chat_group_id BIGINT;

v_owner_request_id BIGINT;
-- Request
v_request_module TEXT;

v_request_status TEXT;
-- Selection
v_expected_status TEXT;

v_selected_raw JSONB;

v_selected_groups BIGINT[];

v_not_left BIGINT[];

v_done_groups BIGINT[];

begin
------------------------------------------------------------------
-- 1. Only self-leave (active -> inactive, removed by itself)
------------------------------------------------------------------
    if not (
        OLD.is_active is true
        and NEW.is_active is false
        and NEW.removed_by_request is not distinct
    from
            NEW.ref_requests_in_record_id_group_member
) then
        return new;
end if;

v_request_id := NEW.ref_requests_in_record_id_group_member::BIGINT;

v_chat_group_id := NEW.ref_chat_groups_in_record_id::BIGINT;

if NEW.removed_date_time is null then
        raise exception
            'Leave denied. removed_date_time is required for Request % in Chat Group %.'
,
            v_request_id
, v_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 2. Chat group must be Active
------------------------------------------------------------------
      if not exists (
    select
        1
    from
        public.chat_groups cg
    where
        cg.in_record_id = v_chat_group_id
        and cg.status = 'Active'
) then
        raise exception
            'Chat Group % does not exist or is not active.'
,
            v_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. Owner cannot leave
------------------------------------------------------------------
    select
    cg.ref_requests_in_record_id_chat_group_owner::BIGINT
    into
    v_owner_request_id
from
    public.chat_groups cg
where
    cg.in_record_id = v_chat_group_id;

if OLD.is_chat_group_owner is true
or v_owner_request_id = v_request_id
    then
        raise exception
            'Leave denied. Chat Group owner Request % cannot leave Chat Group %.'
,
            v_request_id
, v_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 4. Intermediary cannot leave
------------------------------------------------------------------
    if OLD.is_intermediary is true then
        raise exception
            'This request can no longer leave the selected chat group because it is now an Intermediary Member.'
    using ERRCODE = 'P0001'
,
                  DETAIL = format('Request %s, Chat Group %s.', v_request_id, v_chat_group_id);
end if;
------------------------------------------------------------------
-- 5. Request must be open (Problem -> Open, others -> In Progress)
------------------------------------------------------------------
    select
    r.module::TEXT
    , r.status::TEXT
    into
    v_request_module
    , v_request_status
from
    public.requests r
where
    r.in_record_id = v_request_id;

if not found then
        raise exception
            'Leave denied. Request % does not exist.'
,
            v_request_id
    using ERRCODE = 'P0001';
end if;

v_expected_status := case
    when v_request_module = 'Problem' then 'Open'
    else 'In Progress'
end;

if v_request_status is distinct
from
v_expected_status
    then
        raise exception
            'Leave denied. Request % is not open. Current status: %.'
,
            v_request_id
, v_request_status
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 6. Resolve "Leave a ChatGroup" actionable
------------------------------------------------------------------
    select
    a.in_record_id
    into
    v_actionable_id
from
    public.actionables a
where
    a.request_subject = v_request_id
    and a.actionable_category = 'Collaborations'
    and a.actionable_name = 'Leave a ChatGroup'
order by
    a.in_record_id desc
limit 1;

if v_actionable_id is null then
        raise exception
            'Leave denied. "Leave a ChatGroup" actionable does not exist for Request %.'
,
            v_request_id
    using ERRCODE = 'P0001';
end if;
-- Serialize processing of this actionable's rows
    perform pg_advisory_xact_lock(v_actionable_id::BIGINT);
------------------------------------------------------------------
-- 9. Verify the actual completed step
------------------------------------------------------------------
    select
    s.in_record_id
    , s.step_metadata
    into
    v_step_id
    , v_step_metadata
from
    public.actionables_steps s
where
    s.ref_actionables_in_record_id = v_actionable_id
    and s.step_no = 1
    and s.status = 'Complete'
order by
    s.in_record_id desc
limit 1;

if not found then
        raise exception
            'Leave denied. Authorized Step 1 % is not actually complete.'
,
            v_step_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 10. Selected chat groups from step metadata
--
-- Path: leaveChatGroupsMetadata.leftChatGroups[].chatGroupId
-- Read from "metadata" first, then "draftedData".
------------------------------------------------------------------
v_selected_raw := coalesce(
        v_step_metadata #> '{metadata,leaveChatGroupsMetadata,leftChatGroups}',
        v_step_metadata #> '{draftedData,leaveChatGroupsMetadata,leftChatGroups}'
    );

if v_selected_raw is null
or jsonb_typeof(v_selected_raw) <> 'array'
or jsonb_array_length(v_selected_raw) = 0
    then
        raise exception
            'Leave denied. At least one selected chat group is required. Step %.'
,
            v_step_id
    using ERRCODE = 'P0001';
end if;

if exists (
    select
        1
    from
        jsonb_array_elements(v_selected_raw) as x(item)
    where
        coalesce(x.item ->> 'chatGroupId', '') !~ '^[0-9]+$'
) then
        raise exception
            'Leave denied. Each selected chat group must have a numeric chatGroupId.'
    using ERRCODE = 'P0001';
end if;

select
    array_agg((x.item ->> 'chatGroupId')::BIGINT)
    into
    v_selected_groups
from
    jsonb_array_elements(v_selected_raw) as x(item);

if cardinality(v_selected_groups)
       <> (
    select
        count(distinct g)
    from
        unnest(v_selected_groups) as g
)
    then
        raise exception
            'Leave denied. Duplicate chat groups in selection.'
    using ERRCODE = 'P0001';
end if;

if not (
    v_chat_group_id = any(v_selected_groups)
) then
        raise exception
            'Leave denied. Chat Group % is not selected in actionable %.'
,
            v_chat_group_id
, v_actionable_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 11. All-or-nothing: every selected group must be left
------------------------------------------------------------------
    select
    array_agg(g order by g)
    into
    v_not_left
from
    unnest(v_selected_groups) as g
where
    not exists (
        select
            1
        from
            public.chat_groups_members cgm
        where
            cgm.ref_chat_groups_in_record_id = g
            and cgm.ref_requests_in_record_id_group_member = v_request_id
            and cgm.is_active is false
            and cgm.removed_by_request = v_request_id
    );

if v_not_left is not null then
        raise exception
            'Please try after some time'
    using ERRCODE = 'P0001'
,
                  DETAIL = format(
                      'Request %s has not left selected Chat Groups %s.',
                      v_request_id, v_not_left
                  );
end if;

raise notice
        'Leave validated. Actionable %, Step %, Request %, Processed %/%.'
,
        v_actionable_id
, v_step_id
, v_request_id
, v_chat_group_id
, cardinality(v_selected_groups);

return new;
end;

$function$
;
