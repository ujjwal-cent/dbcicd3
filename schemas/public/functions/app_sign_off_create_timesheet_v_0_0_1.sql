-- DROP FUNCTION public.app_sign_off_create_timesheet_v_0_0_1(record_id, record_id, record_id, record_id, single_line_text, date_time, date_time, multiline_text, record_id);

CREATE OR REPLACE FUNCTION public.app_sign_off_create_timesheet_v_0_0_1(p_request_id record_id, p_professional_user_id record_id, p_actionable_id record_id, p_actionable_step_id record_id, p_task single_line_text, p_from_datetime date_time, p_to_datetime date_time, p_description multiline_text, p_timesheet_id record_id DEFAULT NULL::bigint)
 RETURNS TABLE(timesheet_id record_id, calculated_hours decimal1)
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_duration NUMERIC;
    v_allocated_quantity NUMERIC := 0;
    v_usage_row RECORD;
    v_timesheet_id record_id;
    v_existing_timesheet RECORD;
BEGIN

    -- Validate input times
    IF (p_from_datetime.date_part + p_from_datetime.time_part) >= (p_to_datetime.date_part + p_to_datetime.time_part) THEN
        RAISE EXCEPTION 'Invalid time range: from_datetime must be before to_datetime';
    END IF;



    -- Calculate duration in hours
    v_duration := EXTRACT(EPOCH FROM (
        (p_to_datetime.date_part + p_to_datetime.time_part) - 
        (p_from_datetime.date_part + p_from_datetime.time_part)
    )) / 3600;

IF v_duration < 0.25 THEN
    RAISE EXCEPTION
        'Timesheet duration cannot be less than 15 minutes';
END IF;
   ------------------------------------------------------------------
-- Create New / Reuse Existing Timesheet
------------------------------------------------------------------
IF p_timesheet_id IS NULL THEN

    -- Check for overlapping timesheets for the same professional
    IF EXISTS (
        SELECT 1
        FROM timesheet t
        WHERE t.ref_users_in_record_id_professional = p_professional_user_id
          AND t.status IN ('Open', 'Awaiting Approval', 'Approve')
          AND tsrange(
                (t.from_date_time).date_part + (t.from_date_time).time_part,
                (t.to_date_time).date_part + (t.to_date_time).time_part
              ) && tsrange(
                (p_from_datetime).date_part + (p_from_datetime).time_part,
                (p_to_datetime).date_part + (p_to_datetime).time_part
              )
    ) THEN
        RAISE EXCEPTION 'Timesheet overlaps with an existing timesheet for this professional';
    END IF;

INSERT INTO public.timesheet (
        ref_users_in_record_id_professional,
        ref_requests_in_record_id_request,
        from_date_time,
        to_date_time,
        status,
        ref_actionables_in_record_id,
        description,
        ref_actionables_steps_in_record_id
    )
    VALUES (
        p_professional_user_id,
        p_request_id,
        p_from_datetime,
        p_to_datetime,
        'Awaiting Approval',
        p_actionable_id,
        p_description,
        p_actionable_step_id
    )
    RETURNING in_record_id
    INTO v_timesheet_id;

ELSE

    ------------------------------------------------------------------
    -- Resolve Existing Timesheet
    ------------------------------------------------------------------
    SELECT *
    INTO v_existing_timesheet
    FROM public.timesheet
    WHERE in_record_id = p_timesheet_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Timesheet % not found',
            p_timesheet_id;
    END IF;

    IF v_existing_timesheet.status <> 'Open' THEN
        RAISE EXCEPTION
            'Only Open timesheets can be reused';
    END IF;

    IF v_existing_timesheet.ref_users_in_record_id_professional
       <> p_professional_user_id
    THEN
        RAISE EXCEPTION
            'Timesheet belongs to another professional';
    END IF;

    IF v_existing_timesheet.ref_requests_in_record_id_request
       <> p_request_id
    THEN
        RAISE EXCEPTION
            'Timesheet belongs to another request';
    END IF;

    ------------------------------------------------------------------
    -- Ensure no active usage mapping exists
    ------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM public.timesheet_usage
        WHERE ref_timesheet_in_record_id = p_timesheet_id
          AND ref_usage_in_record_id IS NOT NULL
    ) THEN
        RAISE EXCEPTION
            'Timesheet % is already linked to usage',
            p_timesheet_id;
    END IF;

    ------------------------------------------------------------------
    -- Reuse Timesheet
    ------------------------------------------------------------------
    UPDATE public.timesheet
    SET
        status = 'Awaiting Approval',
        ref_actionables_in_record_id = p_actionable_id,
        ref_actionables_steps_in_record_id = p_actionable_step_id,
        description = p_description
    WHERE in_record_id = p_timesheet_id;

    DELETE
    FROM public.timesheet_usage
    WHERE ref_timesheet_in_record_id = p_timesheet_id;

    v_timesheet_id := p_timesheet_id;

END IF;

------------------------------------------------------------------
-- Find Exact Usage Combination
------------------------------------------------------------------
IF NOT EXISTS (
    SELECT 1
    FROM public.app_sign_off_find_usage_combination(
        p_request_id,
        p_professional_user_id,
        p_task,
        v_duration
    )
) THEN
    RAISE EXCEPTION
        'Insufficient available usage quantity for task %',
        p_task;
END IF;

------------------------------------------------------------------
-- Map Usage + Move to Pending Sign-Off
------------------------------------------------------------------
FOR v_usage_row IN
    SELECT
        u.in_record_id,
        u.quantity
    FROM public.usage u
    INNER JOIN public.app_sign_off_find_usage_combination(
        p_request_id,
        p_professional_user_id,
        p_task,
        v_duration
    ) c
        ON c.usage_id = u.in_record_id
LOOP

    INSERT INTO public.timesheet_usage (
        ref_timesheet_in_record_id,
        ref_usage_in_record_id
    )
    VALUES (
        v_timesheet_id,
        v_usage_row.in_record_id
    );

    UPDATE public.usage
    SET status = 'Pending Sign-Off'
    WHERE in_record_id = v_usage_row.in_record_id;
 v_allocated_quantity :=
        v_allocated_quantity + v_usage_row.quantity;

END LOOP;

    -- Check if sufficient quantity was found
    IF v_allocated_quantity < v_duration THEN
        RAISE EXCEPTION 'Insufficient available usage quantity for task %', p_task;
    END IF;

    -- Return results
    RETURN QUERY
    SELECT v_timesheet_id AS timesheet_id, v_duration::decimal1 AS calculated_hours;

END;
$function$
;
