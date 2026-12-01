-- DROP FUNCTION public.chat_groups_member_001_bookmark_chat(int8, int8, int8, int8, jsonb, timestamptz);

CREATE OR REPLACE FUNCTION public.chat_groups_member_001_bookmark_chat(p_actionable_id bigint, p_step_id bigint, p_step_no bigint, p_request_id bigint, p_step_metadata jsonb, p_step_completion_time timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
------------------------------------------------------------------
-- Extracted from actionable JSON
------------------------------------------------------------------
v_chat_group_id BIGINT;

v_bookmark_message_id BIGINT;
------------------------------------------------------------------
-- Resolved from database
------------------------------------------------------------------
v_member_id BIGINT;

v_member_request_id BIGINT;

v_locked_message_id BIGINT;

v_bookmark_group_id BIGINT;

v_message_sender_id BIGINT;

v_actual_bookmark_id BIGINT;

begin
------------------------------------------------------------------
-- 1. EXTRACT REQUIRED INFORMATION FROM ACTIONABLE JSON
------------------------------------------------------------------

v_chat_group_id :=
    (
        p_step_metadata
        #>> '{metadata,BookmarkChatData,selectedChatGroup,chatGroupId}'
)::BIGINT;

v_bookmark_message_id :=
    (
        p_step_metadata
        #>> '{metadata,BookmarkChatData,bookmarkMessage,messageId}'
)::BIGINT;
------------------------------------------------------------------
-- 2. BOOKMARK MESSAGE ID IS MANDATORY
------------------------------------------------------------------

if v_bookmark_message_id is null then

    raise exception
        'Bookmark denied. Bookmark Message ID is required in actionable metadata. Actionable %, Step %.'
,
        p_actionable_id
,
        p_step_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. CHAT GROUP ID IS MANDATORY
------------------------------------------------------------------

if v_chat_group_id is null then

    raise exception
        'Bookmark denied. Chat Group ID is required in actionable metadata. Actionable %, Step %.'
,
        p_actionable_id
,
        p_step_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 2. NO BOOKMARK
------------------------------------------------------------------

    if v_bookmark_message_id is null then
        return;
end if;
------------------------------------------------------------------
-- 3. CHAT GROUP IS REQUIRED
------------------------------------------------------------------

    if v_chat_group_id is null then

        raise exception
            'Bookmark denied. Chat Group ID is missing from actionable metadata. Actionable %, Step %.'
,
            p_actionable_id
,
            p_step_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 4. RESOLVE ACTIVE CHAT GROUP MEMBER
------------------------------------------------------------------

    select
        cgm.in_record_id::BIGINT
    ,
        cgm.ref_requests_in_record_id_group_member::BIGINT
    ,
        cgm.ref_chat_groups_messages_in_record_id__lock::BIGINT
    into
        v_member_id
    ,
        v_member_request_id
    ,
        v_locked_message_id
from
    public.chat_groups_members as cgm
where
    cgm.in_record_id = cgm.in_record_id
    and cgm.ref_chat_groups_in_record_id = v_chat_group_id
    and cgm.ref_requests_in_record_id_group_member = p_request_id
    and cgm.is_active is true
limit 1;
------------------------------------------------------------------
-- 5. MEMBER MUST EXIST AND BE ACTIVE
------------------------------------------------------------------

    if v_member_id is null then

        raise exception
            'Bookmark denied. Request % is not an active member of Chat Group %.'
,
            p_request_id
,
            v_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 6. BOOKMARK MESSAGE MUST EXIST
------------------------------------------------------------------

    select
        m.ref_chat_groups_in_record_id::BIGINT
    ,
        m.ref_requests_in_record_id_sender::BIGINT
    into
        v_bookmark_group_id
    ,
        v_message_sender_id
from
    public.chat_groups_messages as m
where
    m.in_record_id = v_bookmark_message_id;

if v_bookmark_group_id is null then

        raise exception
            'Bookmark denied. Bookmark Message % does not exist.'
,
            v_bookmark_message_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 7. BOOKMARK MESSAGE MUST BELONG TO SAME CHAT GROUP
------------------------------------------------------------------

    if v_bookmark_group_id <> v_chat_group_id then

        raise exception
            'Bookmark denied. Bookmark Message % belongs to Chat Group %, not Chat Group %.'
,
            v_bookmark_message_id
,
            v_bookmark_group_id
,
            v_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 8. MEMBER CANNOT BOOKMARK THEIR OWN MESSAGE
------------------------------------------------------------------

    if v_message_sender_id = v_member_request_id then

        raise exception
            'Bookmark denied. Member Request % cannot bookmark their own Message %.'
,
            v_member_request_id
,
            v_bookmark_message_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 9. VALIDATE EXISTING PERMANENT READ-LOCK
------------------------------------------------------------------

    if v_locked_message_id is not null then

        if not exists (
    select
        1
    from
        public.chat_groups_messages as lm
    where
        lm.in_record_id = v_locked_message_id
        and lm.ref_chat_groups_in_record_id = v_chat_group_id
)
        then

            raise exception
                'Bookmark denied. Existing permanent Read-lock Message ID % for Chat Group Member % does not exist in Chat Group %.'
,
                v_locked_message_id
,
                v_member_id
,
                v_chat_group_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 10. BOOKMARK MUST BE AFTER PERMANENT READ-LOCK
------------------------------------------------------------------

        if v_bookmark_message_id <= v_locked_message_id then

            raise exception
                'Bookmark denied. Bookmark Message % is at or before the permanent Read-lock Message % for Chat Group Member %.'
,
                v_bookmark_message_id
,
                v_locked_message_id
,
                v_member_id
    using ERRCODE = 'P0001';
end if;
end if;
------------------------------------------------------------------
-- 11. ACTUAL BOOKMARK MUST MATCH ACTIONABLE JSON
------------------------------------------------------------------

    select
        cgm.ref_chat_groups_messages_in_record_id_bookmark::BIGINT
    into
        v_actual_bookmark_id
from
    public.chat_groups_members as cgm
where
    cgm.in_record_id = v_member_id;

if v_actual_bookmark_id is distinct
from
v_bookmark_message_id then

        raise exception
            'Bookmark denied. Actionable Bookmark Message % does not match actual Bookmark Message % for Chat Group Member %.'
,
            v_bookmark_message_id
,
            v_actual_bookmark_id
,
            v_member_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 12. SUCCESS
------------------------------------------------------------------

    raise notice
        'Bookmark validated successfully. Actionable %, Step %, Request %, Group %, Bookmark %, Read-lock %.'
,
        p_actionable_id
,
        p_step_id
,
        p_request_id
,
        v_chat_group_id
,
        v_bookmark_message_id
,
        v_locked_message_id;

return;
end;

$function$
;
