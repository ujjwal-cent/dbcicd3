-- DROP FUNCTION public.chat_groups_001_actionable_steps_gate_consume();

CREATE OR REPLACE FUNCTION public.chat_groups_001_actionable_steps_gate_consume()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
-------------------------------------------------------------------------
-- Binding
-------------------------------------------------------------------------
v_key text;

v_raw text;

v_payload jsonb;
-------------------------------------------------------------------------
-- Authorization
-------------------------------------------------------------------------
v_actionable_id public.record_id;

v_step_id public.record_id;

v_request_id public.record_id;

v_step_no integer;

v_completed_by public.record_id;
-------------------------------------------------------------------------
-- Request
-------------------------------------------------------------------------
v_expected_request public.record_id;

begin
-------------------------------------------------------------------------
-- 1. Resolve expected request
-------------------------------------------------------------------------
v_expected_request :=
        NEW.ref_requests_in_record_id_chat_group_owner;

if v_expected_request is null then
        raise exception
            'Chat group creation denied. Chat group owner request is required.'
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- 2. Resolve "Initiate a New Chat" actionable
--
-- The parent actionable itself does NOT need to be Complete.
-- Step 1 completion is the authorization condition.
-------------------------------------------------------------------------
    select
        a.in_record_id
    into
        v_actionable_id
from
    public.actionables a
where
    a.request_subject = v_expected_request
    and a.actionable_category = 'Collaborations'
    and a.actionable_name = 'Initiate a New Chat'
order by
    a.in_record_id desc
limit 1;
-------------------------------------------------------------------------
-- 3. Actionable must exist
-------------------------------------------------------------------------
    if v_actionable_id is null then
        raise exception
            'Chat group creation denied. "Initiate a New Chat" actionable does not exist for request %.'
,
            v_expected_request
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- 4. Resolve canonical Step 1 transaction binding key
-------------------------------------------------------------------------
v_key :=
        public.chat_groups_001_actionable_steps_binding_key(
            v_actionable_id
    ,
            1
);
-------------------------------------------------------------------------
-- 5. Read transaction-local authorization
-------------------------------------------------------------------------
v_raw :=
        current_setting(
            v_key,
            true
        );
-------------------------------------------------------------------------
-- 6. Authorization is mandatory
-------------------------------------------------------------------------
    if v_raw is null
or btrim(v_raw) = '' then
        raise exception
            'Chat group creation denied. No authorized "Initiate a New Chat" Step 1 exists for request %.'
,
            v_expected_request
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- 7. Parse authorization payload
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
-- 8. Validate mandatory payload structure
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
            'Chat group creation denied. Incomplete "Initiate a New Chat" Step 1 binding payload.'
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- 9. Extract authorization payload
-------------------------------------------------------------------------
v_actionable_id :=
        (
    v_payload ->> 'actionable_id'
)::bigint;

v_step_id :=
        (
    v_payload ->> 'actionable_step_id'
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
-- 10. Validate actionable identity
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
-- 11. Validate actionable ID
-------------------------------------------------------------------------
    if v_actionable_id is distinct
from
       (
    select
        a.in_record_id
    from
        public.actionables a
    where
        a.request_subject = v_expected_request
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
-- 12. Validate Step 1
-------------------------------------------------------------------------
    if v_step_no <> 1 then
        raise exception
            'Chat group creation denied. Only Step 1 can authorize "Initiate a New Chat".'
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- 13. Validate request affinity
-------------------------------------------------------------------------
    if v_request_id is null
or v_request_id is distinct
from
v_expected_request
    then
        raise exception
            'Chat group creation denied. Authorized request % does not match chat group owner request %.'
,
            v_request_id
,
            v_expected_request
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- 14. Verify actual completed Step 1
--
-- The transaction binding alone is not trusted.
-- The actual actionable_steps row must also be Complete.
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
            'Chat group creation denied. Authorized Step 1 % is not actually complete.'
,
            v_step_id
    using ERRCODE = 'P0001';
end if;
-------------------------------------------------------------------------
-- 15. Serialize consumption
-------------------------------------------------------------------------
    perform pg_advisory_xact_lock(v_actionable_id);
-------------------------------------------------------------------------
-- 16. CONSUME AUTHORIZATION
--
-- The binding becomes unavailable for any subsequent Chat Group
-- creation within this transaction.
-------------------------------------------------------------------------
    perform set_config(
        v_key,
        '',
        true
    );
-------------------------------------------------------------------------
-- 17. Authorization consumed successfully
-------------------------------------------------------------------------
    return new;
end;

$function$
;
