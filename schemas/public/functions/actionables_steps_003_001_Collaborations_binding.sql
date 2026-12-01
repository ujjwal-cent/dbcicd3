-- DROP FUNCTION public."actionables_steps_003_001_Collaborations_binding"(record_id, int4, dropdown, record_id, datetime);

CREATE OR REPLACE FUNCTION public."actionables_steps_003_001_Collaborations_binding"(p_actionable_id record_id, p_step_no integer, p_status dropdown, p_completed_by record_id, p_completion_time datetime)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_actionable_name text;

    v_step_id         public.record_id;
    v_completed_by    public.record_id;
    v_completion_time public.datetime;

    v_key             text;
    v_payload         jsonb;
    v_existing        text;
BEGIN

    -------------------------------------------------------------------------
    -- Only Step 1
    -------------------------------------------------------------------------
    IF p_step_no <> 1 THEN
        RETURN;
    END IF;


    -------------------------------------------------------------------------
    -- Only Complete
    -------------------------------------------------------------------------
    IF p_status::text <> 'Complete' THEN
        RETURN;
    END IF;


    -------------------------------------------------------------------------
    -- Validate Actionable
    -------------------------------------------------------------------------
    SELECT actionable_name
    INTO v_actionable_name
    FROM public.actionables
    WHERE in_record_id = p_actionable_id;


    IF v_actionable_name IS DISTINCT FROM 'Initiate a New Chat' THEN
        RETURN;
    END IF;


    -------------------------------------------------------------------------
    -- Get Step 1
    -------------------------------------------------------------------------
    SELECT
        s.in_record_id,
        s.ref_users_in_record_id_completed_by,
        s.step_completion_time
    INTO
        v_step_id,
        v_completed_by,
        v_completion_time
    FROM public.actionables_steps s
    WHERE s.ref_actionables_in_record_id = p_actionable_id
      AND s.step_no = 1;


    -------------------------------------------------------------------------
    -- Step must exist
    -------------------------------------------------------------------------
    IF v_step_id IS NULL THEN
        RAISE EXCEPTION
            'Cannot bind "Initiate a New Chat". Step 1 does not exist for Actionable %.',
            p_actionable_id
            USING ERRCODE = 'P0001';
    END IF;


    -------------------------------------------------------------------------
    -- Completion fields
    --
    -- Prefer the NEW values passed by the trigger.
    -------------------------------------------------------------------------
    v_completed_by :=
        COALESCE(
            p_completed_by,
            v_completed_by
        );

    v_completion_time :=
        COALESCE(
            p_completion_time,
            v_completion_time
        );


    IF v_completed_by IS NULL THEN
        RAISE EXCEPTION
            'Cannot bind "Initiate a New Chat". Step 1 %. completed_by is NULL.',
            v_step_id
            USING ERRCODE = 'P0001';
    END IF;


    IF v_completion_time IS NULL THEN
        RAISE EXCEPTION
            'Cannot bind "Initiate a New Chat". Step 1 %. step_completion_time is NULL.',
            v_step_id
            USING ERRCODE = 'P0001';
    END IF;


    -------------------------------------------------------------------------
    -- Canonical binding key
    -------------------------------------------------------------------------
    v_key :=
        public.chat_groups_001_actionable_steps_binding_key(
            p_actionable_id,
            p_step_no
        );


    -------------------------------------------------------------------------
    -- Build authorization payload
    -------------------------------------------------------------------------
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
                    SELECT a.request_subject
                    FROM public.actionables a
                    WHERE a.in_record_id = p_actionable_id
                ),

            'completed_by',
                v_completed_by,

            'completed_at',
                v_completion_time
        );


    -------------------------------------------------------------------------
    -- IMPORTANT:
    --
    -- If an authorization already exists in this transaction, do not
    -- overwrite it.
    -------------------------------------------------------------------------
    v_existing :=
        current_setting(
            v_key,
            true
        );


    IF v_existing IS NULL
       OR btrim(v_existing) = ''
    THEN

        PERFORM set_config(
            v_key,
            v_payload::text,
            true
        );

    END IF;

END;
$function$
;
