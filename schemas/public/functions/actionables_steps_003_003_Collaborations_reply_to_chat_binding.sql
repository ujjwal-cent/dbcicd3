-- DROP FUNCTION public."actionables_steps_003_003_Collaborations_reply_to_chat_binding"(record_id, int4, dropdown, record_id, datetime);

CREATE OR REPLACE FUNCTION public."actionables_steps_003_003_Collaborations_reply_to_chat_binding"(p_actionable_id record_id, p_step_no integer, p_status dropdown, p_completed_by record_id, p_completion_time datetime)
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

v_key TEXT;

v_payload JSONB;

v_existing TEXT;

begin
------------------------------------------------------------------
-- 1. Only Step 1
------------------------------------------------------------------
    if p_step_no <> 1 then
        return;
end if;
------------------------------------------------------------------
-- 2. Only Complete
------------------------------------------------------------------
    if p_status::TEXT <> 'Complete' then
        return;
end if;
------------------------------------------------------------------
-- 3. Validate Actionable
------------------------------------------------------------------
    select
    a.actionable_name
    into
    v_actionable_name
from
    public.actionables as a
where
    a.in_record_id = p_actionable_id;

if v_actionable_name is distinct
from
'Reply to a Chat' then
        return;
end if;
------------------------------------------------------------------
-- 4. Resolve Step 1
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
            'Cannot bind "Reply to a Chat". Step 1 does not exist for Actionable %.'
,
            p_actionable_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 5. Prefer completion values supplied by the BEFORE trigger
------------------------------------------------------------------
v_completed_by :=
        coalesce(p_completed_by, v_completed_by);

v_completion_time :=
        coalesce(p_completion_time, v_completion_time);

if v_completed_by is null then
        raise exception
            'Cannot bind "Reply to a Chat". Step 1 %. completed_by is NULL.'
,
            v_step_id
    using ERRCODE = 'P0001';
end if;

if v_completion_time is null then
        raise exception
            'Cannot bind "Reply to a Chat". Step 1 %. step_completion_time is NULL.'
,
            v_step_id
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- 6. Canonical binding key
------------------------------------------------------------------
v_key :=
        public.chat_groups_001_actionable_steps_binding_key(
            p_actionable_id
    ,
            p_step_no
);
------------------------------------------------------------------
-- 7. Build authorization payload
------------------------------------------------------------------
v_payload :=
        jsonb_build_object(
            'actionable_step_id',
                v_step_id,

            'actionable_id',
                p_actionable_id,

            'actionable_name',
                v_actionable_name,

            'actionable_category',
                'Collaborations',

            'step_no',
                p_step_no,

            'request_id',
                (
                    select a.request_subject
                    from public.actionables as a
                    where a.in_record_id = p_actionable_id
                ),

            'completed_by',
                v_completed_by,

            'completed_at',
                v_completion_time
        );
------------------------------------------------------------------
-- 8. Preserve existing transaction-local authorization
------------------------------------------------------------------
v_existing :=
        current_setting(v_key, true);

if v_existing is null
or btrim(v_existing) = ''
    then
        perform set_config(
            v_key,
            v_payload::TEXT,
            true
        );
end if;

raise notice
        'Reply-to-Chat binding prepared. Actionable %, Step %, Request %, Completed By %.'
,
        p_actionable_id
,
        v_step_id
,
        (
    select
        a.request_subject
    from
        public.actionables as a
    where
        a.in_record_id = p_actionable_id
)
,
        v_completed_by;
end;

$function$
;
