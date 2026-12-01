-- DROP FUNCTION public."actionables_steps_003_005_Collaborations_update_chat_group_memb"(record_id, int4, dropdown, record_id, datetime);

CREATE OR REPLACE FUNCTION public."actionables_steps_003_005_Collaborations_update_chat_group_memb"(p_actionable_id record_id, p_step_no integer, p_status dropdown, p_completed_by record_id, p_completion_time datetime)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
    v_actionable_name TEXT;

v_step_id public.record_id;

v_completed_by public.record_id;

v_completion_time public.datetime;

v_request_id BIGINT;

v_chat_group_id BIGINT;

v_step_metadata JSONB;

v_key TEXT;

v_payload JSONB;

v_existing TEXT;

begin
    if p_step_no <> 1
or p_status::TEXT <> 'Complete' then
        return;
end if;

select
    a.actionable_name
    , a.request_subject
    into
    v_actionable_name
    , v_request_id
from
    public.actionables a
where
    a.in_record_id = p_actionable_id;

if not found then
        raise exception 'Actionable % does not exist.'
, p_actionable_id;
end if;

if v_actionable_name is distinct
from
'Update ChatGroup Members' then
        return;
end if;

select
        s.in_record_id
    ,
        s.ref_users_in_record_id_completed_by
    ,
        s.step_completion_time
    ,
        s.step_metadata
    into
        v_step_id
    ,
        v_completed_by
    ,
        v_completion_time
    ,
        v_step_metadata
from
    public.actionables_steps s
where
    s.ref_actionables_in_record_id = p_actionable_id
    and s.step_no = 1;

if not found then
        raise exception
            'Step 1 does not exist for Actionable %.'
,
            p_actionable_id;
end if;

v_completed_by := coalesce(p_completed_by, v_completed_by);

v_completion_time := coalesce(p_completion_time, v_completion_time);

if v_request_id is null
or v_completed_by is null
or v_completion_time is null
    then
        raise exception
            'Request ID, completed-by user and completion time are required.';
end if;

if coalesce(
        v_step_metadata #>>
        '{metadata,UpdateRequestMemberMetaData,selectedChatGroup,chatGroupId}',
        ''
    ) !~ '^[0-9]+$'
    then
        raise exception
            'A valid selectedChatGroup.chatGroupId is required.';
end if;

v_chat_group_id := (
        v_step_metadata #>>
        '{metadata,UpdateRequestMemberMetaData,selectedChatGroup,chatGroupId}'
)::BIGINT;

if v_chat_group_id <= 0 then
        raise exception 'Chat Group ID must be positive.';
end if;

v_key :=
        public.chat_groups_001_actionable_steps_binding_key(
            p_actionable_id
    , p_step_no
);

v_payload := jsonb_build_object(
        'actionable_step_id', v_step_id,
        'actionable_id', p_actionable_id,
        'actionable_name', v_actionable_name,
        'actionable_category', 'Collaborations',
        'step_no', p_step_no,
        'request_id', v_request_id,
        'completed_by', v_completed_by,
        'completed_at', v_completion_time,
        'chat_group_id', v_chat_group_id,
        'step_metadata', v_step_metadata
    );

v_existing := current_setting(v_key, true);

if v_existing is null
or btrim(v_existing) = '' then
        perform set_config(v_key, v_payload::TEXT, true);
end if;
-- Context used by the chat_groups_members trigger.
    perform set_config(
        'app.update_chat_group_members_context',
        v_payload::TEXT,
        true
    );
-- Run PRD validation using the metadata already retrieved.
    perform public.chat_groups_002_update_chat_group_members_wrapper(
        v_step_id
    ,
        v_request_id
    ,
        v_chat_group_id
    ,
        v_step_metadata
);

raise notice
        'Update ChatGroup Members validation passed. Actionable %, Step %, Group %.'
,
        p_actionable_id
, v_step_id
, v_chat_group_id;
end;

$function$
;
