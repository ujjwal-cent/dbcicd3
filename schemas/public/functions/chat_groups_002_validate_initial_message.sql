-- DROP FUNCTION public.chat_groups_002_validate_initial_message();

CREATE OR REPLACE FUNCTION public.chat_groups_002_validate_initial_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
    v_owner_request_id BIGINT;

v_message_count BIGINT;

begin
------------------------------------------------------------------
-- 1. RESOLVE CHAT GROUP OWNER
------------------------------------------------------------------
    select
        g.ref_requests_in_record_id_chat_group_owner::BIGINT
    into
        v_owner_request_id
from
    public.chat_groups g
where
    g.in_record_id = NEW.in_record_id;
------------------------------------------------------------------
-- GROUP MUST EXIST
------------------------------------------------------------------
    if v_owner_request_id is null then
        raise exception
            'Chat Group % validation failed. Unable to resolve chat group owner.'
,
            NEW.in_record_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 2. VALIDATE INITIAL MESSAGE
--
-- Requirements:
--
--   message_type:
--       TEXT
--       ATTACHMENT
--       TEXT_WITH_ATTACHMENT
--
--   sender:
--       MUST be the chat group owner
--
-- SYSTEM messages do NOT qualify.
------------------------------------------------------------------
    select
    COUNT(*)
    into
    v_message_count
from
    public.chat_groups_messages m
where
    m.ref_chat_groups_in_record_id = NEW.in_record_id
    and UPPER(m.message_type::TEXT) in
          (
              'TEXT',
              'ATTACHMENT',
              'TEXT_WITH_ATTACHMENT'
    )
    and m.ref_requests_in_record_id_sender::BIGINT
          = v_owner_request_id;
------------------------------------------------------------------
-- 3. MESSAGE IS MANDATORY
------------------------------------------------------------------
    if v_message_count = 0 then

        raise exception
            'Chat Group % creation denied. "Initiate a New Chat" requires at least one initial message of type TEXT, ATTACHMENT, or TEXT_WITH_ATTACHMENT sent by group owner request %.'
,
            NEW.in_record_id
,
            v_owner_request_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- VALIDATION PASSED
------------------------------------------------------------------
    return new;
end;

$function$
;
