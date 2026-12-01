-- DROP FUNCTION public.timesheet_001_012_validate_daily_hours(timesheet, timesheet, text);

CREATE OR REPLACE FUNCTION public.timesheet_001_012_validate_daily_hours(p_new_row timesheet, p_old_row timesheet DEFAULT NULL::timesheet, p_operation text DEFAULT 'INSERT'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_professional_id public.record_id;

    v_new_start timestamp;
    v_new_end   timestamp;

    v_day date;
    v_last_day date;

    v_day_start timestamp;
    v_day_end   timestamp;

    v_existing_hours numeric := 0;
    v_new_hours numeric := 0;
    v_total_hours numeric := 0;

    v_conflicting_record_id public.record_id;
BEGIN
    /*
     * This validation applies only to INSERT and UPDATE.
     */
    IF upper(p_operation) NOT IN ('INSERT', 'UPDATE') THEN
        RETURN;
    END IF;

    /*
     * Validate required values defensively.
     */
    IF p_new_row.ref_users_in_record_id_professional IS NULL THEN
        RAISE EXCEPTION
            'Professional is required for daily timesheet-hour validation.';
    END IF;

    IF p_new_row.from_date_time IS NULL
       OR p_new_row.to_date_time IS NULL THEN
        RAISE EXCEPTION
            'From date/time and to date/time are required.';
    END IF;

    /*
     * Convert the custom public.date_time type into timestamp.
     */
    v_new_start :=
        (p_new_row.from_date_time).date_part
        + (p_new_row.from_date_time).time_part;

    v_new_end :=
        (p_new_row.to_date_time).date_part
        + (p_new_row.to_date_time).time_part;

    IF v_new_start >= v_new_end THEN
        RAISE EXCEPTION
            'Timesheet start date/time must be earlier than end date/time.';
    END IF;

    v_professional_id :=
        p_new_row.ref_users_in_record_id_professional;

    /*
     * Serialize daily-hour validation for the same professional.
     *
     * This prevents two concurrent transactions from both passing
     * the daily-hour check independently.
     */
    PERFORM pg_advisory_xact_lock(
        hashtextextended(
            'timesheet_daily_hours:' || v_professional_id::text,
            0
        )
    );

    /*
     * Validate every calendar day touched by the timesheet.
     */
    v_day := v_new_start::date;
    v_last_day := (v_new_end - interval '1 microsecond')::date;

    WHILE v_day <= v_last_day LOOP

        v_day_start := v_day::timestamp;
        v_day_end   := (v_day + 1)::timestamp;

        /*
         * Calculate only the portion of the new timesheet
         * that belongs to the current calendar day.
         */
        v_new_hours :=
            EXTRACT(
                EPOCH FROM
                (
                    LEAST(v_new_end, v_day_end)
                    -
                    GREATEST(v_new_start, v_day_start)
                )
            ) / 3600.0;

        /*
         * Sum existing timesheet durations for this professional
         * that overlap the current calendar day.
         *
         * The OLD row is excluded during UPDATE because it is
         * being replaced by the NEW row.
         */
        SELECT
            COALESCE(
                SUM(
                    EXTRACT(
                        EPOCH FROM
                        (
                            LEAST(
                                existing_end,
                                v_day_end
                            )
                            -
                            GREATEST(
                                existing_start,
                                v_day_start
                            )
                        )
                    ) / 3600.0
                ),
                0
            )
        INTO v_existing_hours
        FROM
        (
            SELECT
                ts.in_record_id,

                (
                    (ts.from_date_time).date_part
                    +
                    (ts.from_date_time).time_part
                ) AS existing_start,

                (
                    (ts.to_date_time).date_part
                    +
                    (ts.to_date_time).time_part
                ) AS existing_end

            FROM public.timesheet ts

            WHERE ts.ref_users_in_record_id_professional =
                  v_professional_id

              /*
               * Count only active timesheet statuses.
               * Adjust this list if rejected/cancelled statuses
               * are introduced later.
               */
              AND ts.status IN
                  (
                      'Open'::public.dropdown,
                      'Awaiting Approval'::public.dropdown,
                      'Approve'::public.dropdown
                  )

              /*
               * Existing timesheet must overlap this calendar day.
               */
              AND
              (
                  (
                      (ts.from_date_time).date_part
                      +
                      (ts.from_date_time).time_part
                  ) < v_day_end
              )
              AND
              (
                  (
                      (ts.to_date_time).date_part
                      +
                      (ts.to_date_time).time_part
                  ) > v_day_start
              )

              /*
               * Exclude the old row during UPDATE.
               */
              AND
              (
                  p_operation <> 'UPDATE'
                  OR ts.in_record_id IS DISTINCT FROM
                     p_old_row.in_record_id
              )
        ) existing_timesheets;

        v_total_hours :=
            v_existing_hours + v_new_hours;

        IF v_total_hours > 16 THEN
            RAISE EXCEPTION
                'Professional % cannot have more than 16 timesheet hours on %. '
                'Existing hours: %, new hours: %, total hours: %.',
                v_professional_id,
                v_day,
                ROUND(v_existing_hours, 4),
                ROUND(v_new_hours, 4),
                ROUND(v_total_hours, 4)
            USING
                ERRCODE = '23514',
                HINT =
                    'Reduce the timesheet duration or select another calendar day.';
        END IF;

        v_day := v_day + 1;
    END LOOP;
END;
$function$
;
