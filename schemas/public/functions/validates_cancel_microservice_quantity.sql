-- DROP FUNCTION public.validates_cancel_microservice_quantity();

CREATE OR REPLACE FUNCTION public.validates_cancel_microservice_quantity()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$

DECLARE

    ------------------------------------------------------------------
    -- Actionable
    ------------------------------------------------------------------
    v_actionable_name      text;
    v_actionable_category  text;
    v_request_id           bigint;
    v_module               text;

    ------------------------------------------------------------------
    -- Cancellation Metadata
    ------------------------------------------------------------------
    v_ms_id                bigint;
    v_quantity             bigint;

    ------------------------------------------------------------------
    -- Validation
    ------------------------------------------------------------------
    v_in_progress_qty      bigint;

BEGIN

    ------------------------------------------------------------------
    -- 1. ONLY VALIDATE WHEN STEP IS COMPLETE
    ------------------------------------------------------------------
    IF NEW.status <> 'Complete' THEN
        RETURN NEW;
    END IF;


    ------------------------------------------------------------------
    -- 2. RESOLVE ACTIONABLE ONLY
    --
    -- IMPORTANT:
    -- Do NOT join requests here.
    --
    -- User-level actionables such as "Raise a Request" may not have
    -- request_subject, and that is perfectly valid.
    ------------------------------------------------------------------
    SELECT
        initcap(lower(trim(a.actionable_name))),
        initcap(lower(trim(a.actionable_category))),
        a.request_subject::bigint
    INTO
        v_actionable_name,
        v_actionable_category,
        v_request_id
    FROM public.actionables a
    WHERE a.in_record_id = NEW.ref_actionables_in_record_id;


    ------------------------------------------------------------------
    -- 3. ACTIONABLE REFERENCE ITSELF MUST BE VALID
    ------------------------------------------------------------------
    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Invalid actionable reference: %.',
            NEW.ref_actionables_in_record_id;
    END IF;


    ------------------------------------------------------------------
    -- 4. THIS FUNCTION ONLY APPLIES TO CANCEL MICROservice ACTIONABLES
    --
    -- Examples that will simply RETURN NEW here:
    --
    -- Raise a Request
    -- Add Timesheet
    -- Sign Off
    -- Request Work
    -- etc.
    ------------------------------------------------------------------
    IF NOT (
        v_actionable_category = 'Orders'
        AND
        v_actionable_name IN (
            'Cancel Microservice Quantity',
            'Cancel Microservice Quantity (Bulk)'
        )
    )
    THEN
        RETURN NEW;
    END IF;


    ------------------------------------------------------------------
    -- 5. CANCELLATION ACTIONABLE MUST HAVE A REQUEST
    ------------------------------------------------------------------
    IF v_request_id IS NULL THEN
        RAISE EXCEPTION
            'Request reference is mandatory for actionable "%".',
            v_actionable_name;
    END IF;


    ------------------------------------------------------------------
    -- 6. RESOLVE REQUEST MODULE
    ------------------------------------------------------------------
    SELECT
        initcap(lower(trim(r.module)))
    INTO
        v_module
    FROM public.requests r
    WHERE r.in_record_id = v_request_id;


    ------------------------------------------------------------------
    -- Request referenced by cancellation actionable must exist
    ------------------------------------------------------------------
    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Invalid request reference % for actionable "%".',
            v_request_id,
            v_actionable_name;
    END IF;


    ------------------------------------------------------------------
    -- 7. ONLY APPLY FOR ROLES
    ------------------------------------------------------------------
    IF v_module <> 'Roles' THEN
        RETURN NEW;
    END IF;


    ------------------------------------------------------------------
    -- 8. RESOLVE STEP 1 METADATA
    ------------------------------------------------------------------
    SELECT
        COALESCE(
            (ast.step_metadata -> 'metadata' ->> 'msId')::bigint,
            (ast.step_metadata -> 'draftedData' ->> 'msId')::bigint
        ),
        COALESCE(
            (ast.step_metadata -> 'metadata' ->> 'quantity')::bigint,
            (ast.step_metadata -> 'draftedData' ->> 'quantity')::bigint
        )
    INTO
        v_ms_id,
        v_quantity
    FROM public.actionables_steps ast
    WHERE ast.ref_actionables_in_record_id =
          NEW.ref_actionables_in_record_id
      AND ast.step_no = 1;


    ------------------------------------------------------------------
    -- 9. VALIDATE METADATA
    ------------------------------------------------------------------
    IF v_ms_id IS NULL THEN
        RAISE EXCEPTION
            'Microservice SKU is mandatory for cancellation.';
    END IF;


    IF v_quantity IS NULL
       OR v_quantity <= 0
    THEN
        RAISE EXCEPTION
            'Cancel quantity must be greater than 0.';
    END IF;


    ------------------------------------------------------------------
    -- 10. VALIDATE LATEST CANCELLABLE QUANTITY
    ------------------------------------------------------------------
    SELECT COUNT(*)
    INTO v_in_progress_qty
    FROM (

        SELECT u.in_record_id
        FROM public.usage u
        WHERE u.ref_requests_in_record_id = v_request_id
          AND u.ref_services_sku_in_record_id = v_ms_id
          AND u.status = 'Delivery In Progress'
        ORDER BY
            u.in_added_time DESC,
            u.in_record_id DESC
        LIMIT v_quantity

    ) x;


    ------------------------------------------------------------------
    -- 11. VALIDATE REQUESTED QUANTITY
    ------------------------------------------------------------------
    IF v_in_progress_qty < v_quantity THEN
        RAISE EXCEPTION
            'Latest cancellable In Progress quantity (%) is less than requested cancel quantity (%) for SKU %.',
            v_in_progress_qty,
            v_quantity,
            v_ms_id;
    END IF;


    ------------------------------------------------------------------
    -- VALIDATION PASSED
    ------------------------------------------------------------------
    RETURN NEW;

END;
$function$
;
