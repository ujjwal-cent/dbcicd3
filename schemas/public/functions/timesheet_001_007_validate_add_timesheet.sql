-- DROP FUNCTION public.timesheet_001_007_validate_add_timesheet(timesheet);

CREATE OR REPLACE FUNCTION public.timesheet_001_007_validate_add_timesheet(p_new_row timesheet)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_scope           text;
    v_actionable_name text;
BEGIN
    ------------------------------------------------------------------
    -- Resolve actionable
    ------------------------------------------------------------------
    SELECT
        a.actionable_name,
        CASE
            WHEN a.ref_requests_in_record_id IS NOT NULL THEN 'Request'
            WHEN a.ref_users_in_record_id_initiated_at IS NOT NULL THEN 'User'
            ELSE NULL
        END
    INTO
        v_actionable_name,
        v_scope
    FROM public.actionables a
    WHERE a.in_record_id = p_new_row.ref_actionables_in_record_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Actionable % does not exist.',
            p_new_row.ref_actionables_in_record_id
            USING ERRCODE = '23503';
    END IF;

    ------------------------------------------------------------------
    -- Applicable only for Add Timesheet
    ------------------------------------------------------------------
    IF v_actionable_name <> 'Add Timesheet' THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Validate scope
    ------------------------------------------------------------------
    CASE v_scope

        ------------------------------------------------------------------
        -- Request Based
        ------------------------------------------------------------------
        WHEN 'Request' THEN

            IF p_new_row.ref_requests_in_record_id_request IS NULL THEN
                RAISE EXCEPTION
                    'Request-based Add Timesheet requires ref_requests_in_record_id_request.'
                    USING ERRCODE = '23514';
            END IF;

        ------------------------------------------------------------------
        -- User Based
        ------------------------------------------------------------------
        WHEN 'User' THEN
            -- Request is optional.
            NULL;

        ------------------------------------------------------------------
        -- Invalid Scope
        ------------------------------------------------------------------
        ELSE

            RAISE EXCEPTION
                'Unable to determine actionable scope for actionable %.',
                p_new_row.ref_actionables_in_record_id
                USING ERRCODE = '23514';

    END CASE;

END;
$function$
;
