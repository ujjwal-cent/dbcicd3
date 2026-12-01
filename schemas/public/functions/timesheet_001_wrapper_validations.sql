-- DROP FUNCTION public.timesheet_001_wrapper_validations();

CREATE OR REPLACE FUNCTION public.timesheet_001_wrapper_validations()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_start_ts timestamp;
    v_end_ts   timestamp;
    v_bypass   BOOLEAN := FALSE;
BEGIN
    ------------------------------------------------------------------
    -- 001 Mandatory
    ------------------------------------------------------------------
    PERFORM public.timesheet_001_001_validate_mandatory(NEW);

    ------------------------------------------------------------------
    -- 002 Time validation
    ------------------------------------------------------------------
    SELECT start_ts, end_ts
    INTO v_start_ts, v_end_ts
    FROM public.timesheet_001_002_validate_time_range(
        NEW.from_date_time,
        NEW.to_date_time
    );

    ------------------------------------------------------------------
    -- 003 Backdate
    ------------------------------------------------------------------
    PERFORM public.timesheet_001_003_validate_backdate(
        TG_OP,
        NEW,
        CASE WHEN TG_OP = 'UPDATE' THEN OLD ELSE NULL END
    );

    ------------------------------------------------------------------
    -- 004 Status normalization
    ------------------------------------------------------------------
    NEW.status := public.timesheet_001_004_normalize_status(NEW.status);


    ------------------------------------------------------------------
    -- 004 Daily professional-hour validation
    ------------------------------------------------------------------
	PERFORM public.timesheet_001_012_validate_daily_hours(
	    NEW,
	    CASE
	        WHEN TG_OP = 'UPDATE' THEN OLD
	        ELSE NULL
	    END,
	    TG_OP
	);

    ------------------------------------------------------------------
    -- 005 Actionable scope validation
    ------------------------------------------------------------------
    PERFORM public.timesheet_001_007_validate_add_timesheet(NEW);

    ------------------------------------------------------------------
    -- 007 Timesheet allowed by config
    ------------------------------------------------------------------
    PERFORM public.actionables_metadata_004_timesheet_config(NEW, TG_OP);

	------------------------------------------------------------------
	-- 008 Step owner validation
	------------------------------------------------------------------
	PERFORM public.timesheet_001_005_validate_professional(NEW);

    ------------------------------------------------------------------
    -- 009 Usage linkage validation
    ------------------------------------------------------------------
    PERFORM public.timesheet_001_006_validate_usage_link(NEW);
	------------------------------------------------------------------
	-- 009 Update Timesheet validation
	------------------------------------------------------------------
	PERFORM public.timesheet_001_008_validate_update_timesheet(
	    NEW,
	    CASE WHEN TG_OP = 'UPDATE' THEN OLD ELSE NULL END,
	    TG_OP
	);

	------------------------------------------------------------------
	-- 009 Link Timesheet validation
	------------------------------------------------------------------
    PERFORM public.timesheet_001_009_validate_link_timesheet(
    NEW,
    CASE WHEN TG_OP = 'UPDATE' THEN OLD ELSE NULL END,
    TG_OP
    );

	------------------------------------------------------------------
	-- 010 Unlink Timesheet validation
	------------------------------------------------------------------
	PERFORM public.timesheet_001_010_validate_unlink_timesheet(
	    NEW,
	    CASE WHEN TG_OP = 'UPDATE' THEN OLD ELSE NULL END,
	    TG_OP
	);

	------------------------------------------------------------------
	-- 011 Actionable context validation
	------------------------------------------------------------------
	PERFORM public.timesheet_001_011_validate_actionable_context(
	    NEW,
	    CASE WHEN TG_OP = 'UPDATE' THEN OLD ELSE NULL END,
	    TG_OP
	);

    ------------------------------------------------------------------
    -- FINAL RETURN
    ------------------------------------------------------------------
    RETURN NEW;
END;
$function$
;
