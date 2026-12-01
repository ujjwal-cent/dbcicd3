-- DROP FUNCTION public."actionables_steps_003_006_Collaborations_leave_chat_group_bind"(record_id, int4, dropdown, record_id, datetime);

CREATE OR REPLACE FUNCTION public."actionables_steps_003_006_Collaborations_leave_chat_group_bind"(p_actionable_id record_id, p_step_no integer, p_status dropdown, p_completed_by record_id, p_completion_time datetime)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
    v_actionable_name TEXT;

v_request_id BIGINT;

v_step_id public.record_id;

v_completed_by public.record_id;

v_completion_time public.datetime;

v_key TEXT;

v_payload JSONB;

v_existing TEXT;

begin
------------------------------------------------------------------
-- 1. Only Step 1 + Complete
------------------------------------------------------------------
    if p_step_no <> 1
or p_status::TEXT <> 'Complete' then
        return;
end if;
------------------------------------------------------------------
-- 2. Validate Actionable
------------------------------------------------------------------
    select
        a.actionable_name
    ,
        a.request_subject::BIGINT
    into
        v_actionable_name
    ,
        v_request_id
from
    public.actionables as a
where
    a.in_record_id = p_actionable_id;

if v_actionable_name is distinct
from
'Leave a ChatGroup' then
        return;
end if;

if v_request_id is null then
        raise exception
            'Cannot bind "Leave a ChatGroup". Actionable % has no request.'
,
            p_actionable_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 3. Resolve Step 1
------------------------------------------------------------------
    select
        s.in_record_id
    ,
        s.ref_users_in_record_id_completed_by
    ,
        s.step_completion_time
    into
        v_step_id
    ,
        v_completed_by
    ,
        v_completion_time
from
    public.actionables_steps as s
where
    s.ref_actionables_in_record_id = p_actionable_id
    and s.step_no = 1;

if v_step_id is null then
        raise exception
            'Cannot bind "Leave a ChatGroup". Step 1 does not exist for Actionable %.'
,
            p_actionable_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 4. Prefer completion values supplied by the trigger
------------------------------------------------------------------
v_completed_by := coalesce(p_completed_by, v_completed_by);

v_completion_time := coalesce(p_completion_time, v_completion_time);

if v_completed_by is null
or v_completion_time is null then
        raise exception
            'Cannot bind "Leave a ChatGroup". Completed-by user and completion time are required. Actionable %, Step %.'
,
            p_actionable_id
, v_step_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 5. Canonical binding key
------------------------------------------------------------------
v_key :=
        public.chat_groups_001_actionable_steps_binding_key(
            p_actionable_id
    ,
            p_step_no
);
------------------------------------------------------------------
-- 6. Build authorization payload
--    (fields read by chat_groups_members_003_leave_actionable_gate_consume)
------------------------------------------------------------------
v_payload := jsonb_build_object(
        'actionable_step_id', v_step_id,
        'actionable_id', p_actionable_id,
        'actionable_name', v_actionable_name,
        'actionable_category', 'Collaborations',
        'step_no', p_step_no,
        'request_id', v_request_id,
        'completed_by', v_completed_by,
        'completed_at', v_completion_time
    );
------------------------------------------------------------------
-- 7. Do not overwrite an existing binding in this transaction
------------------------------------------------------------------
v_existing := current_setting(v_key, true);

if v_existing is null
or btrim(v_existing) = '' then
        perform set_config(v_key, v_payload::TEXT, true);
end if;

raise notice
        'Leave a ChatGroup binding prepared. Actionable %, Step %, Request %, Completed By %.'
,
        p_actionable_id
, v_step_id
, v_request_id
, v_completed_by;
end;

$function$
;
