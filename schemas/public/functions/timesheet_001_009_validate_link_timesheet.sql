-- DROP FUNCTION public.timesheet_001_009_validate_link_timesheet(timesheet, timesheet, text);

CREATE OR REPLACE FUNCTION public.timesheet_001_009_validate_link_timesheet(p_new_row timesheet, p_old_row timesheet, p_operation text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_actionable_name      text;
    v_request_owner        bigint;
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
    -- Only for Link Timesheet
    ------------------------------------------------------------------
    IF v_actionable_name <> 'Link Timesheet' THEN
        RETURN;
    END IF;

	------------------------------------------------------------------
	-- Link validation
	------------------------------------------------------------------
	IF p_old_row.ref_requests_in_record_id_request IS NOT NULL THEN
	    RAISE EXCEPTION
	        'Timesheet is already linked to Request %.',
	        p_old_row.ref_requests_in_record_id_request
	        USING ERRCODE = '23514';
	END IF;
	
	IF p_new_row.ref_requests_in_record_id_request IS NULL THEN
	    RAISE EXCEPTION
	        'Link Timesheet requires ref_requests_in_record_id_request.'
	        USING ERRCODE = '23514';
	END IF;
	
	IF p_new_row.ref_requests_in_record_id_request =
	   p_old_row.ref_requests_in_record_id_request THEN
	    RAISE EXCEPTION
	        'Link Timesheet must link the Timesheet to a Request.'
	        USING ERRCODE = '23514';
	END IF;
    ------------------------------------------------------------------
    -- Request is mandatory
    ------------------------------------------------------------------
    IF p_new_row.ref_requests_in_record_id_request IS NULL THEN
        RAISE EXCEPTION
            'Link Timesheet requires ref_requests_in_record_id_request.'
            USING ERRCODE = '23514';
    END IF;

    ------------------------------------------------------------------
    -- Resolve Request Owner
    ------------------------------------------------------------------
    SELECT r.ref_users_in_record_id_owner
      INTO v_request_owner
      FROM public.requests r
     WHERE r.in_record_id =
           p_new_row.ref_requests_in_record_id_request;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Request % does not exist.',
            p_new_row.ref_requests_in_record_id_request
            USING ERRCODE = '23503';
    END IF;

    ------------------------------------------------------------------
    -- Validate Owner
    ------------------------------------------------------------------
    IF v_request_owner IS DISTINCT FROM
       p_new_row.ref_users_in_record_id_professional THEN

        RAISE EXCEPTION
            'Timesheet Professional (%) must match Request Owner (%) for Link Timesheet.',
            p_new_row.ref_users_in_record_id_professional,
            v_request_owner
            USING ERRCODE = '23514';

    END IF;

END;
$function$
;
