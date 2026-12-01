-- DROP FUNCTION public.chat_groups_messages_002_reply_actionable_gate_consume();

CREATE OR REPLACE FUNCTION public.chat_groups_messages_002_reply_actionable_gate_consume()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
-- Binding
v_key TEXT;

v_raw TEXT;

v_payload JSONB;

v_step_metadata JSONB;
-- Authorization
v_actionable_id public.record_id;

v_step_id public.record_id;

v_request_id public.record_id;

v_step_no INTEGER;

v_completed_by public.record_id;

v_completed_at TIMESTAMPTZ;
-- Resolved actionable
v_expected_actionable public.record_id;
-- Chat data
v_chat_group_id BIGINT;

v_member_id BIGINT;

v_old_lock_id BIGINT;

v_parent_message_id BIGINT;

v_parent_group_id BIGINT;

begin
------------------------------------------------------------------
-- BYPASS REPLY ACTIONABLE VALIDATION FOR SYSTEM MESSAGES
------------------------------------------------------------------
if NEW.message_type::TEXT = 'SYSTEM' then

    if NEW.system_event is null
       
    then
        raise exception
            'System message denied. system_event must be set.'
    using ERRCODE = 'P0001';
end if;

raise notice
        'Reply actionable validation bypassed for SYSTEM message %. Group %, Event %.'
,
        NEW.in_record_id
,
        NEW.ref_chat_groups_in_record_id
,
        NEW.system_event;

return new;
end if;
--------------------------------------------------------------
-- 1. Resolve sender request
--------------------------------------------------------------
    if NEW.ref_requests_in_record_id_sender is null then
        raise exception
            'Reply denied. Sender request is required.'
    using ERRCODE = 'P0001';
end if;

v_request_id := NEW.ref_requests_in_record_id_sender;
-- BYPASS REPLY VALIDATION FOR THE FIRST MESSAGE IN A CHAT GROUP
------------------------------------------------------------------
if not exists (
    select
        1
    from
        public.chat_groups_messages m
    where
        m.ref_chat_groups_in_record_id =
          NEW.ref_chat_groups_in_record_id
        and m.in_record_id <> NEW.in_record_id
) then
    raise notice
        'Reply validation bypassed: Message % is the first message in Chat Group %.'
,
        NEW.in_record_id
,
        NEW.ref_chat_groups_in_record_id;

return new;
end if;
--------------------------------------------------------------
-- 2. Resolve Reply actionable for the sender
--------------------------------------------------------------
    select
    a.in_record_id
    into
    v_expected_actionable
from
    public.actionables as a
where
    a.request_subject = v_request_id
    and a.actionable_category = 'Collaborations'
    and a.actionable_name = 'Reply to a Chat'
order by
    a.in_record_id desc
limit 1;

if v_expected_actionable is null then
        raise exception
            'Reply denied. "Reply to a Chat" actionable does not exist for sender request %.'
,
            v_request_id
    using ERRCODE = 'P0001';
end if;
--------------------------------------------------------------
-- 3. resolve chat group id
--------------------------------------------------------------
v_chat_group_id := NEW.ref_chat_groups_in_record_id;
--------------------------------------------------------------
-- 9. Resolve active member and previous read-lock
--------------------------------------------------------------
    select
        cgm.in_record_id
    ,
        cgm.ref_chat_groups_messages_in_record_id__lock
    into
        v_member_id
    ,
        v_old_lock_id
from
    public.chat_groups_members as cgm
where
    cgm.ref_chat_groups_in_record_id = v_chat_group_id
    and cgm.ref_requests_in_record_id_group_member = v_request_id
    and cgm.is_active is true
    for
update;
    
    if v_member_id is null then
        raise exception
            'Reply denied. Sender request % is not an active member of Chat Group %.'
    ,
            v_request_id
    ,
            v_chat_group_id
        using ERRCODE = 'P0001';
end if;
--------------------------------------------------------------
-- 10. Validate parent message against the inserted message
--------------------------------------------------------------
v_parent_message_id :=
        NEW.ref_chat_thread_in_record_id_parent;

if v_parent_message_id is not null then
        select
    m.ref_chat_groups_in_record_id
        into
    v_parent_group_id
from
    public.chat_groups_messages as m
where
    m.in_record_id = v_parent_message_id;

if v_parent_group_id is null
or v_parent_group_id is distinct
from
v_chat_group_id
        then
            raise exception
                'Reply denied. Parent message % does not exist in Chat Group %.'
,
                v_parent_message_id
,
                v_chat_group_id
    using ERRCODE = 'P0001';
end if;
end if;
--------------------------------------------------------------
-- 11. Validate previous read-lock
--------------------------------------------------------------
    if v_old_lock_id is not null
and not exists (
    select
        1
    from
        public.chat_groups_messages as m
    where
        m.in_record_id = v_old_lock_id
        and m.ref_chat_groups_in_record_id = v_chat_group_id
)
    then
        raise exception
            'Reply denied. Read-lock ID % does not exist in Chat Group %.'
,
            v_old_lock_id
,
            v_chat_group_id
    using ERRCODE = 'P0001';
end if;
--------------------------------------------------------------
-- 13. Update member read-lock to this exact message
--------------------------------------------------------------
    update
    public.chat_groups_members
set
        ref_chat_groups_messages_in_record_id__lock = NEW.in_record_id
    ,
        read_locked_at = CURRENT_TIMESTAMP
where
    in_record_id = v_member_id
    and ref_chat_groups_in_record_id = v_chat_group_id
    and ref_requests_in_record_id_group_member = v_request_id
    and is_active is true;

if not found then
        raise exception
            'Reply denied. Could not update read-lock for member %.'
,
            v_member_id
    using ERRCODE = 'P0001';
end if;
--------------------------------------------------------------
-- 13.B Verify the read-lock now points to the new message
--------------------------------------------------------------
    if not exists (
    select
        1
    from
        public.chat_groups_members as cgm
    where
        cgm.in_record_id = v_member_id
        and cgm.ref_chat_groups_in_record_id = v_chat_group_id
        and cgm.ref_requests_in_record_id_group_member = v_request_id
        and cgm.is_active is true
        and cgm.ref_chat_groups_messages_in_record_id__lock
              = NEW.in_record_id
)
    then
        raise exception
            'Reply denied. Read-lock message ID was not updated. Previous read-lock ID % is outdated; expected new message ID % for member %.'
,
            v_old_lock_id
,
            NEW.in_record_id
,
            v_member_id
    using ERRCODE = 'P0001';
end if;

raise notice
        'Reply validated. Actionable %, Step %, Message %, Group %, Member %, Parent %, Previous lock %.'
,
        v_actionable_id
,
        v_step_id
,
        NEW.in_record_id
,
        v_chat_group_id
,
        v_member_id
,
        v_parent_message_id
,
        v_old_lock_id;

return new;
end;

$function$
;
