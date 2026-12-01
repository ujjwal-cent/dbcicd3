-- DROP FUNCTION public.check_master_key_requests(text, int8);

CREATE OR REPLACE FUNCTION public.check_master_key_requests(p_table_api_name text, p_master_key bigint)
 RETURNS TABLE(request_id bigint, ticket_number bigint, summary text, description text, module text, status text, owner_id bigint, owner_full_name text)
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_master_table_id bigint;
BEGIN

    SELECT mt.in_record_id
    INTO v_master_table_id
    FROM public.master_table mt
    WHERE mt.table_api_name = p_table_api_name;

    IF v_master_table_id IS NULL THEN
        RAISE EXCEPTION
            'Table api name "%" does not exist in master_table',
            p_table_api_name;
    END IF;

    RETURN QUERY
    SELECT
        r.in_record_id::bigint AS request_id,
        r.ticket_number::bigint,
        r.summary::text,
        r.description::text,
        r.module::text,
        r.status::text,
        r.owner::bigint AS owner_id,
        COALESCE(
            NULLIF(
                btrim(
                    concat_ws(
                        ' ',
                        u.first_name::text,
                        NULLIF(u.last_name::text, '.')
                    )
                ),
                ''
            ),
            u.email_address::text
        )::text AS owner_full_name
    FROM public.master_key mk
    CROSS JOIN LATERAL jsonb_each(
        COALESCE(mk.in_ref_master_request_id, '{}'::jsonb)
    ) j
    CROSS JOIN LATERAL jsonb_array_elements_text(j.value) request_id_text
    JOIN public.requests r
        ON r.in_record_id::bigint = request_id_text::bigint
    LEFT JOIN public.users u
        ON u.in_record_id::bigint = r.owner::bigint
    WHERE mk.in_record_id = p_master_key
      AND mk.in_ref_master_table = v_master_table_id
    ORDER BY r.in_record_id;

END;
$function$
;
