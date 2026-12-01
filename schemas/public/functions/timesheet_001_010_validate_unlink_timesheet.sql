-- DROP FUNCTION public.timesheet_001_010_validate_unlink_timesheet(timesheet, timesheet, text);

CREATE OR REPLACE FUNCTION public.timesheet_001_010_validate_unlink_timesheet(p_new_row timesheet, p_old_row timesheet, p_operation text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_actionable_name text;
BEGIN
    ------------------------------------------------------------------
    -- Only applicable on UPDATE
    ------------------------------------------------------------------
    IF p_operation <> 'UPDATE' THEN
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
    -- Only for Unlink Timesheet
    ------------------------------------------------------------------
    IF v_actionable_name <> 'Unlink Timesheet' THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Timesheet must already be linked
    ------------------------------------------------------------------
    IF p_old_row.ref_requests_in_record_id_request IS NULL THEN
        RAISE EXCEPTION
            'Timesheet is not linked to any Request.'
            USING ERRCODE = '23514';
    END IF;

    ------------------------------------------------------------------
    -- Request reference must be removed
    ------------------------------------------------------------------
    IF p_new_row.ref_requests_in_record_id_request IS NOT NULL THEN
        RAISE EXCEPTION
            'Unlink Timesheet requires ref_requests_in_record_id_request to be NULL.'
            USING ERRCODE = '23514';
    END IF;

END;
$function$
;
