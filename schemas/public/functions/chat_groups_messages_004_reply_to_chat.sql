-- DROP FUNCTION public.chat_groups_messages_004_reply_to_chat(int8, int8, int8, int8, jsonb, timestamptz);

CREATE OR REPLACE FUNCTION public.chat_groups_messages_004_reply_to_chat(p_actionable_id bigint, p_step_id bigint, p_step_no bigint, p_request_id bigint, p_step_metadata jsonb, p_step_completion_time timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$

declare
    v_chat_group_id BIGINT;

v_message_id BIGINT;

v_chat_group_member_id BIGINT;

v_locked_message_id BIGINT;

v_parent_message_id BIGINT;

v_parent_group_id BIGINT;

begin

    raise notice
        'Invoked chat_group_messages_004_reply_to_chat(). Actionable %, Step %, Request %.'
,
        p_actionable_id
,
        p_step_id
,
        p_request_id;
------------------------------------------------------------------
-- 1. EXTRACT CHAT GROUP FROM ACTIONABLE STEP METADATA
------------------------------------------------------------------


v_chat_group_id := (
        coalesce(
            p_step_metadata #>> '{metadata,ReplyMessageData,selectedChatGroup,chatGroupId}',
            p_step_metadata #>> '{metadata,selectedChatGroup,chatGroupId}'
        )
)::BIGINT;

if v_chat_group_id is null then

        raise exception
            'Reply denied. Chat group ID is missing from ReplyMessageData. Actionable %, Step %.'
,
            p_actionable_id
,
            p_step_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 2. FIND THE CHAT MESSAGE CREATED FOR THIS REPLY ACTIONABLE
------------------------------------------------------------------
--
-- The completed actionable is correlated to the actual message
-- using:
--
--   1. Sender request
--   2. Chat group from actionable metadata
--   3. Message sent time
--
-- The message must be within +/- 1 minute of the actionable
-- step completion time.
------------------------------------------------------------------

    select
        m.in_record_id
    into
        v_message_id
from
    public.chat_groups_messages as m
where
    m.ref_chat_groups_in_record_id = v_chat_group_id
    and m.ref_requests_in_record_id_sender = p_request_id
    and m.message_sent_at between
            p_step_completion_time - interval '1 minute'
            and
            p_step_completion_time + interval '1 minute'
order by
        ABS(
            extract(
                EPOCH from
                (m.message_sent_at - p_step_completion_time)
            )
        )
    ,
        m.in_record_id desc
limit 1;

if v_message_id is null then

        raise exception
            'Reply denied. No chat message found for actionable %, request %, chat group %, completion time %. The reply message must exist within 1 minute of actionable completion.'
,
            p_actionable_id
,
            p_request_id
,
            v_chat_group_id
,
            p_step_completion_time
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. RESOLVE ACTIVE CHAT GROUP MEMBER AND CURRENT READ-LOCK
------------------------------------------------------------------

    select
        cgm.in_record_id
    ,
        cgm.ref_chat_groups_messages_in_record_id__lock
    into
        v_chat_group_member_id
    ,
        v_locked_message_id
from
    public.chat_groups_members as cgm
where
    cgm.ref_chat_groups_in_record_id = v_chat_group_id
    and cgm.ref_requests_in_record_id_group_member = p_request_id
    and cgm.is_active is true
limit 1;

if v_chat_group_member_id is null then

        raise exception
            'Reply denied. Sender is not an active member of Chat Group %. Request %.'
,
            v_chat_group_id
,
            p_request_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 4. UPDATE READ-LOCK
------------------------------------------------------------------
--
-- IMPORTANT:
--
-- v_locked_message_id contains the OLD lock.
--
-- The database row is updated to the newly identified reply
-- message, but v_locked_message_id remains unchanged.
--
-- If a later validation fails, the transaction rolls back this
-- update.
------------------------------------------------------------------

    update
    public.chat_groups_members
set
        ref_chat_groups_messages_in_record_id__lock = v_message_id
    ,
        read_locked_at = CURRENT_TIMESTAMP
where
    in_record_id = v_chat_group_member_id
    and ref_chat_groups_in_record_id = v_chat_group_id
    and ref_requests_in_record_id_group_member = p_request_id
    and is_active is true;
------------------------------------------------------------------
-- 5. RESOLVE PARENT MESSAGE FROM THE ACTUAL CHAT MESSAGE
------------------------------------------------------------------
--
-- Parent is NOT present in the actionable metadata structure.
-- Therefore it must come from chat_groups_messages itself.
------------------------------------------------------------------

    select
        m.ref_chat_thread_in_record_id_parent
    into
        v_parent_message_id
from
    public.chat_groups_messages as m
where
    m.in_record_id = v_message_id;
------------------------------------------------------------------
-- 6. VALIDATE PARENT MESSAGE
------------------------------------------------------------------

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
or v_parent_group_id <> v_chat_group_id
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
------------------------------------------------------------------
-- 7. VALIDATE OLD READ-LOCK
------------------------------------------------------------------
--
-- NULL old lock is allowed.
--
-- If an old lock exists, it must point to a message belonging
-- to this same chat group.
------------------------------------------------------------------

    if v_locked_message_id is not null then

        if not exists (
    select
        1
    from
        public.chat_groups_messages as m
    where
        m.in_record_id = v_locked_message_id
        and m.ref_chat_groups_in_record_id = v_chat_group_id
) then

            raise exception
                'Reply denied. Read-lock ID % does not exist in Chat Group %.'
,
                v_locked_message_id
,
                v_chat_group_id
    using ERRCODE = 'P0001';
end if;
end if;
------------------------------------------------------------------
-- 8. SUCCESS
------------------------------------------------------------------

    raise notice
        'Reply validated successfully. Actionable %, Step %, Message %, Group %, Parent %, Old Lock %.'
,
        p_actionable_id
,
        p_step_id
,
        v_message_id
,
        v_chat_group_id
,
        v_parent_message_id
,
        v_locked_message_id;

return;
end;

$function$
;
