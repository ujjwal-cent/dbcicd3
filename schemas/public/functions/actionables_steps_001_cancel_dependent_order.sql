-- DROP FUNCTION public.actionables_steps_001_cancel_dependent_order(record_id, int4, dropdown);

CREATE OR REPLACE FUNCTION public.actionables_steps_001_cancel_dependent_order(p_actionable_id record_id, p_step_no integer, p_status dropdown)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_actionable_name text;
    v_metadata jsonb;
    v_request_id public.record_id;

    r jsonb;

    v_ms_id public.record_id;
    v_cancel_qty numeric;
    v_in_progress_qty numeric;
BEGIN
    -------------------------------------------------------------------------
    -- Only validate Step 2 Completion
    -------------------------------------------------------------------------
    IF p_step_no <> 2 THEN
        RETURN;
    END IF;

    IF p_status <> 'Complete' THEN
        RETURN;
    END IF;

    -------------------------------------------------------------------------
    -- Validate Actionable Name
    -------------------------------------------------------------------------
    SELECT actionable_name
    INTO v_actionable_name
    FROM public.actionables
    WHERE in_record_id = p_actionable_id;

    IF v_actionable_name IS DISTINCT FROM 'Cancel Dependent Request Order' THEN
        RETURN;
    END IF;

    -------------------------------------------------------------------------
    -- Fetch Step 1 Metadata
    -------------------------------------------------------------------------
    SELECT step_metadata
    INTO v_metadata
    FROM public.actionables_steps
    WHERE ref_actionables_in_record_id = p_actionable_id
      AND step_no = 1;

    IF v_metadata IS NULL THEN
        RAISE EXCEPTION
            'Step 1 metadata is missing for Actionable %.',
            p_actionable_id;
    END IF;

    v_request_id :=
        (v_metadata->'metadata'->>'dependentRequestId')::bigint;

    IF v_request_id IS NULL THEN
        RAISE EXCEPTION
            'Dependent Request Id is missing.';
    END IF;

    -------------------------------------------------------------------------
    -- Validate each Microservice
    -------------------------------------------------------------------------
    FOR r IN
        SELECT value
        FROM jsonb_array_elements(
            v_metadata->'metadata'->'microservices'
        )
    LOOP

        v_ms_id :=
            (r->>'msId')::bigint;

        v_cancel_qty :=
            (r->>'quantity')::numeric;

        SELECT COALESCE(SUM(quantity),0)
        INTO v_in_progress_qty
        FROM public."usage"
        WHERE ref_requests_in_record_id = v_request_id
          AND ref_services_sku_in_record_id = v_ms_id
          AND status = 'Delivery In Progress';

        IF v_cancel_qty > v_in_progress_qty THEN
            RAISE EXCEPTION
                USING
                    ERRCODE = 'P0001',
                    MESSAGE = format(
                        'Cannot complete cancellation. Requested Quantity (%s) exceeds current Delivery In Progress Quantity (%s) for Microservice %s.',
                        v_cancel_qty,
                        v_in_progress_qty,
                        v_ms_id
                    );
        END IF;

    END LOOP;

END;
$function$
;
