-- DROP FUNCTION public.actionables_steps_transaction_binding_apply(int8, int8, int8, timestamptz);

CREATE OR REPLACE FUNCTION public.actionables_steps_transaction_binding_apply(p_step_id bigint, p_actionable_id bigint, p_completed_by bigint, p_completion_time timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_key                 TEXT;
    v_payload             JSONB;
    v_existing             TEXT;

    v_actionable_category TEXT;
    v_actionable_name     TEXT;
    v_request_id          BIGINT;
BEGIN

    ------------------------------------------------------------------
    -- Resolve parent actionable
    ------------------------------------------------------------------
    SELECT
        a.actionable_category,
        a.actionable_name,
        a.ref_requests_in_record_id
    INTO
        v_actionable_category,
        v_actionable_name,
        v_request_id
    FROM public.actionables a
    WHERE a.in_record_id = p_actionable_id;


    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Cannot bind actionable step %. Parent actionable % does not exist.',
            p_step_id,
            p_actionable_id
            USING ERRCODE = 'P0001';
    END IF;


    ------------------------------------------------------------------
    -- User-initiated actionables do not participate in request binding
    ------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM public.actionables a
        WHERE a.in_record_id = p_actionable_id
          AND a.ref_users_in_record_id_initiated_at IS NOT NULL
    ) THEN
        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- No request = nothing to bind
    ------------------------------------------------------------------
    IF v_request_id IS NULL THEN
        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Canonical binding key
    ------------------------------------------------------------------
    v_key :=
        public.cns_actionable_binding_key(
            v_actionable_category,
            v_actionable_name
        );


    ------------------------------------------------------------------
    -- Binding payload
    ------------------------------------------------------------------
    v_payload :=
        jsonb_build_object(
            'actionable_id', p_actionable_id,
            'step_id',       p_step_id,
            'request_id',    v_request_id,
            'completed_by',  p_completed_by,
            'completed_at',  p_completion_time
        );


    ------------------------------------------------------------------
    -- Idempotent transaction-local binding
    ------------------------------------------------------------------
    v_existing := current_setting(v_key, true);

    IF v_existing IS NULL
       OR btrim(v_existing) = ''
    THEN
        PERFORM set_config(
            v_key,
            v_payload::TEXT,
            true
        );
    END IF;

END;
$function$
;
