-- DROP FUNCTION public.fn_create_work_allocation_service(int8, int8, int8);

CREATE OR REPLACE FUNCTION public.fn_create_work_allocation_service(p_problem_id bigint, p_immediate_parent bigint, p_service_owner bigint)
 RETURNS TABLE(actionable_id bigint, step_id bigint, service_id bigint)
 LANGUAGE plpgsql
AS $function$
DECLARE
    ------------------------------------------------------------------
    -- SESSION
    ------------------------------------------------------------------
    v_current_user_uuid UUID := 'fcde397a-076f-45a8-965a-38447306d3b3';

    ------------------------------------------------------------------
    -- FIXED VALUES
    ------------------------------------------------------------------
    v_service_sku_id BIGINT := 3113;
    v_quantity       INT    := 1;

BEGIN

    ------------------------------------------------------------------
    -- SESSION CONTEXT
    ------------------------------------------------------------------
    PERFORM set_config(
        'app.CURRENT_USER_ID',
        v_current_user_uuid::text,
        true
    );

    ------------------------------------------------------------------
    -- 1. CREATE ACTIONABLE
    ------------------------------------------------------------------
    INSERT INTO public.actionables (
        request_subject,
        actionable_category,
        actionable_name
    )
    VALUES (
        p_problem_id,
        'Request',
        'Raise Services'
    )
    RETURNING in_record_id
    INTO actionable_id;

    ------------------------------------------------------------------
    -- 2. CREATE STEP AS PLANNED
    ------------------------------------------------------------------
    INSERT INTO public.actionables_steps (
        ref_actionables_in_record_id,
        ref_requests_in_record_id_assigned_to,
        step_no,
        status
    )
    VALUES (
        actionable_id,
        p_problem_id,
        1,
        'Planned'
    )
    RETURNING in_record_id
    INTO step_id;

    ------------------------------------------------------------------
    -- 3. CREATE SERVICE REQUEST
    --    OWNER IS NULL INITIALLY
    ------------------------------------------------------------------
    INSERT INTO public.requests (
        request_dependency,
        request_origin,
        summary,
        module,
        owner,
        status
    )
    VALUES (
        'Dependent',
        'Internal',
        'Work Allocation || Service',
        'Services',
        NULL,
        'Backlog'
    )
    RETURNING in_record_id
    INTO service_id;

    ------------------------------------------------------------------
    -- 4. ATTACH SKU
    ------------------------------------------------------------------
    INSERT INTO public.requests_services (
        ref_services_sku,
        quantity,
        immediate_parent,
        ref_requests_record_id
    )
    VALUES (
        v_service_sku_id,
        v_quantity,
        p_immediate_parent,
        service_id
    );

    ------------------------------------------------------------------
    -- 5. ASSIGN SERVICE OWNER
    ------------------------------------------------------------------
    UPDATE public.requests
    SET owner = p_service_owner
    WHERE in_record_id = service_id;

    ------------------------------------------------------------------
    -- 6. COMPLETE STEP
    ------------------------------------------------------------------
    UPDATE public.actionables_steps
    SET status = 'Complete'
    WHERE in_record_id = step_id;

    ------------------------------------------------------------------
    -- 7. COMPLETE ACTIONABLE
    ------------------------------------------------------------------
    UPDATE public.actionables
    SET actionable_status = 'Complete'
    WHERE in_record_id = actionable_id;

    ------------------------------------------------------------------
    -- LOGS
    ------------------------------------------------------------------
    RAISE NOTICE 'Actionable: %', actionable_id;
    RAISE NOTICE 'Step: %', step_id;
    RAISE NOTICE 'Service: %', service_id;
    RAISE NOTICE 'SUCCESS';

    ------------------------------------------------------------------
    -- RETURN GENERATED IDs
    ------------------------------------------------------------------
    RETURN NEXT;

END;
$function$
;
