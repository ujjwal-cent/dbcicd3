-- DROP FUNCTION public.check_timesheet_per_user(record_id);

CREATE OR REPLACE FUNCTION public.check_timesheet_per_user(p_user_record_id record_id)
 RETURNS TABLE(work_date date, total_hours numeric)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT
        (t.from_date_time).date_part AS work_date,
        ROUND(
            SUM(
                EXTRACT(
                    EPOCH FROM (
                        (t.to_date_time).date_part
                        + (t.to_date_time).time_part
                        - (t.from_date_time).date_part
                        - (t.from_date_time).time_part
                    )
                )
            ) / 3600.0,
            2
        ) AS total_hours
    FROM public.timesheet t
    WHERE t.ref_users_in_record_id_professional = p_user_record_id
    GROUP BY (t.from_date_time).date_part
    ORDER BY work_date DESC;
$function$
;
