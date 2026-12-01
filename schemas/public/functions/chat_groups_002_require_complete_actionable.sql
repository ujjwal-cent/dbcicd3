-- DROP FUNCTION public.chat_groups_002_require_complete_actionable();

CREATE OR REPLACE FUNCTION public.chat_groups_002_require_complete_actionable()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
    v_actionable_id public.record_id;

v_key text;

v_raw text;

v_payload jsonb;

v_step_id public.record_id;

v_request_id public.record_id;

v_completed_by public.record_id;

v_step_no integer;

begin
-------------------------------------------------------------------------
-- Resolve "Initiate a New Chat" actionable
--
-- IMPORTANT:
-- The parent actionable does NOT need to be Complete.
-- Step 1 completion is the authorization condition.
-------------------------------------------------------------------------
    select
        a.in_record_id
    into
        v_actionable_id
from
    public.actionables a
where
    a.request_subject = NEW.ref_requests_in_record_id_chat_group_owner
    and a.actionable_category = 'Collaborations'
    and a.actionable_name = 'Initiate a New Chat'
order by
    a.in_record_id desc
limit 1;
-------------------------------------------------------------------------
-- Actionable must exist
-------------------------------------------------------------------------
    if v_actionable_id is null then
        raise exception
            'Chat group creation denied. "Initiate a New Chat" actionable does not exist for request %.'
,
            NEW.ref_requests_in_record_id_chat_group_owner
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- Resolve canonical Step 1 transaction binding key
-------------------------------------------------------------------------
v_key :=
        public.chat_groups_001_actionable_steps_binding_key(
            v_actionable_id
    ,
            1
);
-------------------------------------------------------------------------
-- Read transaction-local binding
-------------------------------------------------------------------------
v_raw := current_setting(v_key, true);
-------------------------------------------------------------------------
-- Step 1 completion binding is mandatory
-------------------------------------------------------------------------
    if v_raw is null
or btrim(v_raw) = '' then
        raise exception
            'Chat group creation denied. "Initiate a New Chat" Step 1 must be completed in this transaction for request %.'
,
            NEW.ref_requests_in_record_id_chat_group_owner
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- Parse binding payload
-------------------------------------------------------------------------
    begin

        v_payload := v_raw::jsonb;

exception
when others then
            raise exception
                'Chat group creation denied. Invalid "Initiate a New Chat" Step 1 binding payload.'
    using ERRCODE = 'P0001';
end;
-------------------------------------------------------------------------
-- Required payload fields
-------------------------------------------------------------------------
    if not (
        v_payload ? 'actionable_step_id'
        and v_payload ? 'actionable_id'
        and v_payload ? 'request_id'
        and v_payload ? 'actionable_category'
        and v_payload ? 'actionable_name'
        and v_payload ? 'step_no'
        and v_payload ? 'completed_by'
        and v_payload ? 'completed_at'
) then

        raise exception
            'Chat group creation denied. Invalid "Initiate a New Chat" Step 1 binding payload.'
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- Extract binding
-------------------------------------------------------------------------
v_step_id :=
        (
    v_payload ->> 'actionable_step_id'
)::bigint;

v_actionable_id :=
        (
    v_payload ->> 'actionable_id'
)::bigint;

v_request_id :=
        (
    v_payload ->> 'request_id'
)::bigint;

v_step_no :=
        (
    v_payload ->> 'step_no'
)::integer;

v_completed_by :=
        (
    v_payload ->> 'completed_by'
)::bigint;
-------------------------------------------------------------------------
-- Validate category
-------------------------------------------------------------------------
    if v_payload ->> 'actionable_category'
       is distinct
from
'Collaborations'
    then

        raise exception
            'Chat group creation denied. Invalid actionable category "%".'
,
            v_payload ->> 'actionable_category'
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- Validate actionable name
-------------------------------------------------------------------------
    if v_payload ->> 'actionable_name'
       is distinct
from
'Initiate a New Chat'
    then

        raise exception
            'Chat group creation denied. Invalid actionable "%".'
,
            v_payload ->> 'actionable_name'
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- Validate Step 1
-------------------------------------------------------------------------
    if v_step_no <> 1 then

        raise exception
            'Chat group creation denied. Only Step 1 can authorize "Initiate a New Chat".'
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- Validate actionable identity
-------------------------------------------------------------------------
    if v_actionable_id is distinct
from
       (
    select
        a.in_record_id
    from
        public.actionables a
    where
        a.request_subject =
                 NEW.ref_requests_in_record_id_chat_group_owner
        and a.actionable_category = 'Collaborations'
        and a.actionable_name = 'Initiate a New Chat'
    order by
        a.in_record_id desc
    limit 1
)
    then

        raise exception
            'Chat group creation denied. Invalid actionable binding.'
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- Request affinity
-------------------------------------------------------------------------
    if v_request_id is null
or v_request_id is distinct
from
          NEW.ref_requests_in_record_id_chat_group_owner
    then

        raise exception
            'Chat group creation denied. Actionable request % does not match chat group owner request %.'
,
            v_request_id
,
            NEW.ref_requests_in_record_id_chat_group_owner
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- Verify Step 1
--
-- We verify the actual row as well as the transaction binding.
-------------------------------------------------------------------------
    if not exists (
    select
        1
    from
        public.actionables_steps s
    where
        s.in_record_id = v_step_id
        and s.ref_actionables_in_record_id = v_actionable_id
        and s.step_no = 1
        and s.status = 'Complete'
        and s.ref_users_in_record_id_completed_by = v_completed_by
        and s.step_completion_time is not null
) then

        raise exception
            'Chat group creation denied. Binding references an invalid completed Step 1.'
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- Single-consumer protection
-------------------------------------------------------------------------
    perform pg_advisory_xact_lock(v_actionable_id);
-------------------------------------------------------------------------
-- Authorization successful
-------------------------------------------------------------------------
    return new;
end;

$function$
;
