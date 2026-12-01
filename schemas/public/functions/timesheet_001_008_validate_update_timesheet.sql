-- DROP FUNCTION public.timesheet_001_008_validate_update_timesheet(timesheet, timesheet, text);

CREATE OR REPLACE FUNCTION public.timesheet_001_008_validate_update_timesheet(p_new_row timesheet, p_old_row timesheet, p_operation text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_actionable_name text;
BEGIN
    ------------------------------------------------------------------
    -- INSERT
    ------------------------------------------------------------------
    IF p_operation = 'INSERT' THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Resolve Actionable
    ------------------------------------------------------------------
    SELECT actionable_name
      INTO v_actionable_name
      FROM public.actionables
     WHERE in_record_id = p_new_row.ref_actionables_in_record_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Actionable % does not exist.',
            p_new_row.ref_actionables_in_record_id
            USING ERRCODE = '23503';
    END IF;

    ------------------------------------------------------------------
    -- Update Timesheet cannot modify Request
    ------------------------------------------------------------------
    IF v_actionable_name = 'Update Timesheet'
       AND p_new_row.ref_requests_in_record_id_request
           IS DISTINCT FROM
           p_old_row.ref_requests_in_record_id_request THEN

        RAISE EXCEPTION
            'Update Timesheet actionable cannot modify ref_requests_in_record_id_request. Use Link Timesheet or Unlink Timesheet instead.'
            USING ERRCODE = '23514';

    END IF;

END;
$function$
;
