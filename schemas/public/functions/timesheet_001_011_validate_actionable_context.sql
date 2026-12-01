-- DROP FUNCTION public.timesheet_001_011_validate_actionable_context(timesheet, timesheet, text);

CREATE OR REPLACE FUNCTION public.timesheet_001_011_validate_actionable_context(p_new_row timesheet, p_old_row timesheet, p_operation text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_business_changed boolean := FALSE;
BEGIN
    ------------------------------------------------------------------
    -- Only applicable on UPDATE
    ------------------------------------------------------------------
    IF p_operation <> 'UPDATE' THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Detect business changes
    ------------------------------------------------------------------
    v_business_changed :=
           p_new_row.ref_users_in_record_id_professional
               IS DISTINCT FROM p_old_row.ref_users_in_record_id_professional
        OR p_new_row.ref_requests_in_record_id_request
               IS DISTINCT FROM p_old_row.ref_requests_in_record_id_request
        OR p_new_row.from_date_time
               IS DISTINCT FROM p_old_row.from_date_time
        OR p_new_row.to_date_time
               IS DISTINCT FROM p_old_row.to_date_time
        OR p_new_row.ref_usage_in_record_id
               IS DISTINCT FROM p_old_row.ref_usage_in_record_id;

    ------------------------------------------------------------------
    -- If no business changes, nothing to validate
    ------------------------------------------------------------------
    IF NOT v_business_changed THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Actionable must change
    ------------------------------------------------------------------
    IF p_new_row.ref_actionables_in_record_id
       IS NOT DISTINCT FROM
       p_old_row.ref_actionables_in_record_id THEN

        RAISE EXCEPTION
            'Business fields were modified without changing ref_actionables_in_record_id.'
            USING ERRCODE = '23514';

    END IF;

    ------------------------------------------------------------------
    -- Step must change
    ------------------------------------------------------------------
    IF p_new_row.ref_actionables_steps_in_record_id
       IS NOT DISTINCT FROM
       p_old_row.ref_actionables_steps_in_record_id THEN

        RAISE EXCEPTION
            'Business fields were modified without changing ref_actionables_steps_in_record_id.'
            USING ERRCODE = '23514';

    END IF;

END;
$function$
;
