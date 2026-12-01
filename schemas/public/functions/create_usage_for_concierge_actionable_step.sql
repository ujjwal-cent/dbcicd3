-- DROP FUNCTION public.create_usage_for_concierge_actionable_step();

CREATE OR REPLACE FUNCTION public.create_usage_for_concierge_actionable_step()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE

    ------------------------------------------------------------------
    -- ACTIONABLE
    ------------------------------------------------------------------
    v_actionable_id              BIGINT;
    v_actionable_name            TEXT;
    v_actionable_category        TEXT;

    ------------------------------------------------------------------
    -- REQUEST
    ------------------------------------------------------------------
    v_request_id                 BIGINT;
    v_request_owner_id           BIGINT;
    v_request_owner_name         TEXT;

    ------------------------------------------------------------------
    -- STEP
    ------------------------------------------------------------------
    v_step_id                    BIGINT;
    v_step_no                    TEXT;
    v_step_owner_id              BIGINT;
    v_completed_by_id            BIGINT;

    ------------------------------------------------------------------
    -- COMPLETER
    ------------------------------------------------------------------
    v_solution_owner_name        TEXT;
    v_solution_owner_practice    TEXT;

    ------------------------------------------------------------------
    -- USAGE
    ------------------------------------------------------------------
    v_usage_id                   BIGINT;
    v_task                       TEXT;

BEGIN

    ------------------------------------------------------------------
    -- 1. ONLY PROCESS COMPLETED STEPS
    ------------------------------------------------------------------

    IF NEW.status::TEXT <> 'Complete' THEN
        RETURN NEW;
    END IF;


    ------------------------------------------------------------------
    -- 2. ONLY PROCESS THE ACTUAL TRANSITION TO COMPLETE
    ------------------------------------------------------------------

    IF TG_OP = 'UPDATE'
       AND OLD.status::TEXT = 'Complete'
    THEN
        RETURN NEW;
    END IF;


    ------------------------------------------------------------------

    -- 3. REQUIRED COMPLETION USER

    ------------------------------------------------------------------



    v_completed_by_id :=

        NEW.ref_users_in_record_id_completed_by;



    IF v_completed_by_id IS NULL THEN

        RAISE EXCEPTION

            'Cannot create Usage for completed actionable step %: completed_by is NULL.',

            NEW.in_record_id;

    END IF;
    ------------------------------------------------------------------
    -- 4. BASIC STEP VALUES
    ------------------------------------------------------------------

    v_step_id :=
        NEW.in_record_id;

    v_step_no :=
        NEW.step_no::TEXT;

    v_step_owner_id :=
        NEW.ref_users_in_record_id_owner;


    ------------------------------------------------------------------
    -- 5. RESOLVE ACTIONABLE
    ------------------------------------------------------------------

    SELECT
        a.in_record_id,
        a.actionable_name::TEXT,
        a.actionable_category::TEXT,
        a.ref_requests_in_record_id
    INTO
        v_actionable_id,
        v_actionable_name,
        v_actionable_category,
        v_request_id
    FROM public.actionables a
    WHERE a.in_record_id =
          NEW.ref_actionables_in_record_id;

    IF v_actionable_id IS NULL THEN
        RAISE EXCEPTION
            'Actionable % not found for actionable step %.',
            NEW.ref_actionables_in_record_id,
            NEW.in_record_id;
    END IF;


    ------------------------------------------------------------------
    -- 6. RESOLVE REQUEST
    --
    -- For Usage we need the request associated with the actionable.
    --
    -- ref_requests_in_record_id is the primary request reference.
    --
    -- request_subject contains the same request information and can
    -- be used as a fallback.
    ------------------------------------------------------------------

    IF v_request_id IS NULL THEN

        SELECT
            a.request_subject::BIGINT
        INTO
            v_request_id
        FROM public.actionables a
        WHERE a.in_record_id =
              NEW.ref_actionables_in_record_id;

    END IF;


    ------------------------------------------------------------------
    -- No request available.
    ------------------------------------------------------------------

    IF v_request_id IS NULL THEN
        RETURN NEW;
    END IF;


    ------------------------------------------------------------------
    -- 7. DETERMINE STEP OWNER
    ------------------------------------------------------------------


    IF NEW.ref_requests_in_record_id_assigned_to IS NOT NULL THEN

        ----------------------------------------------------------------
        -- REQUEST-BASED STEP
        ----------------------------------------------------------------

        SELECT
            r.ref_users_in_record_id_owner
        INTO
            v_request_owner_id
        FROM public.requests r
        WHERE r.in_record_id =
              NEW.ref_requests_in_record_id_assigned_to;


        IF v_request_owner_id IS NULL THEN
            RETURN NEW;
        END IF;


    ELSIF NEW.ref_users_in_record_id_owner IS NOT NULL THEN

        ----------------------------------------------------------------
        -- DIRECT USER-BASED STEP
        ----------------------------------------------------------------

        v_request_owner_id :=
            NEW.ref_users_in_record_id_owner;

    ELSE

        ----------------------------------------------------------------
        -- NO OWNER DEFINED
        ----------------------------------------------------------------

        RETURN NEW;

    END IF;


    ------------------------------------------------------------------
    -- 8. CONCIERGE CHECK
    ------------------------------------------

    IF v_request_owner_id IS NOT DISTINCT FROM
       v_completed_by_id
    THEN
        RETURN NEW;
    END IF;


------------------------------------------------------------------
-- 8.1 CHECK CONCIERGE ROLE
--
-- Only users mapped to role 119 are treated as Concierge.
------------------------------------------------------------------

IF NOT EXISTS (
    SELECT 1
    FROM public.roles_onboarding ro
    WHERE ro.ref_users_in_record_id = v_completed_by_id
      AND ro.ref_services_sku_roles_in_record_id_role_name = 119
) THEN
    RETURN NEW;
END IF;

    ------------------------------------------------------------------
    -- 9. RESOLVE REQUEST OWNER NAME
    ------------------------------------------------------------------

    SELECT
        u.gen_full_name::TEXT
    INTO
        v_request_owner_name
    FROM public.users u
    WHERE u.in_record_id =
          v_request_owner_id;

    IF v_request_owner_name IS NULL THEN
        RAISE EXCEPTION
            'Cannot create Usage for actionable step %: owner user % not found.',
            NEW.in_record_id,
            v_request_owner_id;
    END IF;


    ------------------------------------------------------------------
    -- 10. RESOLVE COMPLETER NAME
    ------------------------------------------------------------------

    SELECT
        u.gen_full_name::TEXT
    INTO
        v_solution_owner_name
    FROM public.users u
    WHERE u.in_record_id =
          v_completed_by_id;

    IF v_solution_owner_name IS NULL THEN
        RAISE EXCEPTION
            'Cannot create Usage for actionable step %: completed-by user % not found.',
            NEW.in_record_id,
            v_completed_by_id;
    END IF;


    ------------------------------------------------------------------
    -- 11. RESOLVE COMPLETER PRACTICE
    ------------------------------------------------------------------

    SELECT
        p.practice_name_corporate_unit::TEXT
    INTO
        v_solution_owner_practice
    FROM public.users_internal ui
    JOIN public.practices p
      ON p.in_record_id =
         ui.ref_practice_in_record_id
    WHERE ui.ref_users_in_record_id =
          v_completed_by_id;


    ------------------------------------------------------------------
    -- 12. BUILD TASK
    ------------------------------------------------------------------

    v_task :=
        'actionable_name - ' ||
        COALESCE(v_actionable_name, '')
        || ' || '
        || 'actionable_category - ' ||
        COALESCE(v_actionable_category, '')
        || ' || '
        || 'step_id - ' ||
        v_step_id::TEXT
        || ' || '
        || 'step_no - ' ||
        v_step_no;


    ------------------------------------------------------------------
    -- 13. CONCIERGE USAGE VALIDATION BYPASS
    --
    -- This bypass applies only to the Usage INSERT performed by
    -- this Concierge trigger.
    ------------------------------------------------------------------

    PERFORM set_config(
        'app.skip_usage_validations_for_concierge',
        'true',
        true
    );


    ------------------------------------------------------------------
    -- 14. CREATE USAGE
    ------------------------------------------------------------------

    INSERT INTO public.usage (
        ref_requests_in_record_id,
        customer_name_bill_to,
        consumer,
        solution_owner,
        solution_owner_practice,
        quantity_unit,
        micro_pricing_unit,
        unit_price,
        quantity,
        status,
        ref_actionables_in_record_immediate_consumer,
        ref_users_in_record_id_consumer,
        ref_users_in_record_id_customer,
        ref_users_in_record_id_owner,
        task
    )
    VALUES (
        v_request_id,
        v_request_owner_name,
        v_request_owner_name,
        v_solution_owner_name,
        v_solution_owner_practice,
        'Per Actionable',
        NULL,
        0,
        1,
        'Delivered',
        v_actionable_id,
        v_request_owner_id,
        v_request_owner_id,
        v_completed_by_id,
        v_task
    );


    RETURN NEW;

END;

$function$
;
