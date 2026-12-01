-- DROP FUNCTION public.chat_groups_members_002_bookmark_actionable_gate_consume();

CREATE OR REPLACE FUNCTION public.chat_groups_members_002_bookmark_actionable_gate_consume()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
    v_actionable_id BIGINT;

v_actionable_step_id BIGINT;

v_request_id BIGINT;

v_key TEXT;

v_binding_text TEXT;

v_binding JSONB;

v_step_status TEXT;

v_step_metadata JSONB;

v_step_completion_time TIMESTAMPTZ;

v_completed_by BIGINT;

begin
------------------------------------------------------------------
-- 1. PROCESS ONLY ACTUAL BOOKMARK CHANGES
------------------------------------------------------------------
    if NEW.ref_chat_groups_messages_in_record_id_bookmark
       is not distinct
from
       OLD.ref_chat_groups_messages_in_record_id_bookmark
    then
        return new;
end if;
------------------------------------------------------------------
-- 2. RESOLVE MEMBER REQUEST
------------------------------------------------------------------
v_request_id :=
        NEW.ref_requests_in_record_id_group_member::BIGINT;

if v_request_id is null then
        raise exception
            'Bookmark denied. Chat Group Member % has no member request ID.'
,
            NEW.in_record_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. RESOLVE BOOKMARK ACTIONABLE
------------------------------------------------------------------
    select
    a.in_record_id
    into
    v_actionable_id
from
    public.actionables a
where
    a.request_subject = v_request_id
    and a.actionable_category::TEXT = 'Collaborations'
    and a.actionable_name = 'Bookmark Chat'
order by
    a.in_record_id desc
limit 1;

if v_actionable_id is null then
        raise exception
            'Bookmark denied. No Bookmark Chat actionable exists for request %.'
,
            v_request_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 4. READ TRANSACTION-LOCAL BINDING
------------------------------------------------------------------
v_key :=
        public.chat_groups_001_actionable_steps_binding_key(
            v_actionable_id
    ,
            1
);

v_binding_text := current_setting(v_key, true);

if v_binding_text is null
or btrim(v_binding_text) = '' then
        raise exception
            'Bookmark denied. No active binding exists for Actionable %.'
,
            v_actionable_id
    using ERRCODE = 'P0001';
end if;

begin
        v_binding := v_binding_text::JSONB;

exception
when others then
            raise exception
                'Bookmark denied. Invalid binding payload for Actionable %.'
,
                v_actionable_id
    using ERRCODE = 'P0001';
end;
------------------------------------------------------------------
-- 5. VALIDATE BINDING IDENTITY
------------------------------------------------------------------
    if v_binding->>'actionable_id'
           is distinct
from
v_actionable_id::TEXT
or v_binding->>'actionable_name'
           is distinct
from
'Bookmark Chat'
or v_binding->>'actionable_category'
           is distinct
from
'Collaborations'
or v_binding->>'step_no'
           is distinct
from
'1'
or v_binding->>'request_id'
           is distinct
from
v_request_id::TEXT
    then
        raise exception
            'Bookmark denied. Binding identity does not match Actionable % and Request %.'
,
            v_actionable_id
,
            v_request_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 6. RESOLVE STEP ID FROM BINDING
------------------------------------------------------------------
    begin
        v_actionable_step_id :=
            (
    v_binding->>'actionable_step_id'
)::BIGINT;

exception
when others then
            raise exception
                'Bookmark denied. Binding Step ID is missing or invalid for Actionable %.'
,
                v_actionable_id
    using ERRCODE = 'P0001';
end;
------------------------------------------------------------------
-- 7. RE-READ COMPLETED STEP AND ITS METADATA
------------------------------------------------------------------
    select
        s.status::TEXT
    ,
        s.step_metadata
    ,
        s.step_completion_time
    ,
        s.ref_users_in_record_id_completed_by::BIGINT
    into
        v_step_status
    ,
        v_step_metadata
    ,
        v_step_completion_time
    ,
        v_completed_by
from
    public.actionables_steps s
where
    s.in_record_id = v_actionable_step_id
    and s.ref_actionables_in_record_id = v_actionable_id
    and s.step_no = 1;

if not found then
        raise exception
            'Bookmark denied. Step % does not belong to Actionable %.'
,
            v_actionable_step_id
,
            v_actionable_id
    using ERRCODE = 'P0001';
end if;

if v_step_status is distinct
from
'Complete' then
        raise exception
            'Bookmark denied. Step % for Actionable % is not Complete.'
,
            v_actionable_step_id
,
            v_actionable_id
    using ERRCODE = 'P0001';
end if;

if v_step_completion_time is null
or v_completed_by is null then
        raise exception
            'Bookmark denied. Step % is missing completion user or completion time.'
,
            v_actionable_step_id
    using ERRCODE = 'P0001';
end if;

if v_binding->>'completed_by'
       is distinct
from
v_completed_by::TEXT
    then
        raise exception
            'Bookmark denied. Binding completed-by user does not match Step %.'
,
            v_actionable_step_id
    using ERRCODE = 'P0001';
end if;

if v_binding->>'completed_at'
       is distinct
from
v_step_completion_time::TEXT
and
       (
    v_binding->>'completed_at'
)::TIMESTAMPTZ
           is distinct
from
v_step_completion_time
    then
        raise exception
            'Bookmark denied. Binding completion time does not match Step %.'
,
            v_actionable_step_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 8. CALL ORIGINAL BUSINESS-LOGIC VALIDATOR
--
-- This validator checks:
--   * Required group and bookmark message IDs
--   * Active group membership
--   * Target message existence and group membership
--   * Member cannot bookmark their own message
--   * Permanent read-lock integrity
--   * Bookmark must be after permanent read-lock
--   * Actual bookmark matches actionable metadata
------------------------------------------------------------------
    perform public.chat_groups_member_001_bookmark_chat(
        v_actionable_id
    ,
        v_actionable_step_id
    ,
        1::BIGINT
    ,
        v_request_id
    ,
        v_step_metadata
    ,
        v_step_completion_time
);
------------------------------------------------------------------
-- 9. CONSUME AUTHORIZATION ONLY AFTER VALIDATION SUCCEEDS
------------------------------------------------------------------
    perform set_config(v_key, '', true);

raise notice
        'Bookmark Chat binding consumed successfully. Actionable %, Step %, Request %, Member %, Bookmark Message %.'
,
        v_actionable_id
,
        v_actionable_step_id
,
        v_request_id
,
        NEW.in_record_id
,
        NEW.ref_chat_groups_messages_in_record_id_bookmark;

return new;
end;

$function$
;
