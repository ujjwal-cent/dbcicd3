-- DROP FUNCTION public.check_timesheet_details_by_practice(int8);

CREATE OR REPLACE FUNCTION public.check_timesheet_details_by_practice(p_practice_id bigint)
 RETURNS TABLE(gen_full_name single_line_text, ref_requests_in_record_id_request record_id, from_date_time date_time, to_date_time date_time, description multiline_text)
 LANGUAGE plpgsql
 STABLE
AS $function$
BEGIN

    RETURN QUERY

    SELECT
        u1.gen_full_name,
        t1.ref_requests_in_record_id_request,
        t1.from_date_time,
        t1.to_date_time,

        regexp_replace(
            t1.description::text,
            '(.{1,80})(\s+|$)',
            E'\\1\n',
            'g'
        )::public.multiline_text AS description

    FROM public.timesheet t1

    JOIN public.requests_sku_roles r1
        ON t1.ref_requests_in_record_id_request =
           r1.ref_requests_in_record_id
	
	JOIN users u1 
		on t1.ref_users_in_record_id_professional = 
			u1.in_record_id
		

    JOIN public.services_sku_roles r2
        ON r1.ref_services_sku_roles_in_record_id =
           r2.in_record_id

    JOIN public.practices p1
        ON r2.ref_practice_in_record_practice =
           p1.in_record_id

    WHERE t1.ref_requests_in_record_id_request IS NOT NULL
      AND p1.in_record_id = p_practice_id

    ORDER BY
        (t1.from_date_time).date_part DESC,
        (t1.from_date_time).time_part DESC;

END;
$function$
;
