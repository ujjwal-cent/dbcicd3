-- DROP FUNCTION public.app_cds_get_master_tables_v001(int4, int4, text);

CREATE OR REPLACE FUNCTION public.app_cds_get_master_tables_v001(p_page integer DEFAULT 1, p_size integer DEFAULT 10, p_query text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_offset       integer;
    v_total_count  integer;
    v_total_pages  integer;
BEGIN
    p_page := GREATEST(COALESCE(p_page, 1), 1);
    p_size := GREATEST(COALESCE(p_size, 10), 1);

    v_offset := (p_page - 1) * p_size;

    /*
     * Count only master tables configured in
     * master_table_access_control_users
     */
    SELECT COUNT(*)
    INTO v_total_count
    FROM public.master_table mt
    WHERE mt.admin_restricted = false
      AND mt.schema <> 'workflow'
      AND EXISTS (
          SELECT 1
          FROM public.master_table_access_control_users mtacu
          WHERE mtacu.ref_master_table_in_record_id_to = mt.in_record_id
      )
      AND (
          p_query IS NULL
          OR p_query = ''
          OR mt.table_name ILIKE '%' || p_query || '%'
          OR mt.table_api_name ILIKE '%' || p_query || '%'
      );

    v_total_pages :=
        CASE
            WHEN v_total_count = 0 THEN 0
            ELSE CEIL(
                v_total_count::numeric / p_size
            )::integer
        END;

    RETURN jsonb_build_object(
        'content',
        COALESCE(
            (
                SELECT jsonb_agg(
                    jsonb_build_object(
                        'id', t.in_record_id,
                        'name', t.table_name,
                        'apiName', t.table_api_name
                    )
                    ORDER BY t.table_name
                )
                FROM (
                    SELECT
                        mt.in_record_id,
                        mt.table_name,
                        mt.table_api_name
                    FROM public.master_table mt
                    WHERE mt.admin_restricted = false
                      AND mt.schema <> 'workflow'

                      /*
                       * Only tables configured in MTAC Users
                       */
                      AND EXISTS (
                          SELECT 1
                          FROM public.master_table_access_control_users mtacu
                          WHERE mtacu.ref_master_table_in_record_id_to =
                                mt.in_record_id
                      )

                      AND (
                          p_query IS NULL
                          OR p_query = ''
                          OR mt.table_name ILIKE '%' || p_query || '%'
                          OR mt.table_api_name ILIKE '%' || p_query || '%'
                      )

                    ORDER BY mt.table_name
                    LIMIT p_size
                    OFFSET v_offset
                ) t
            ),
            '[]'::jsonb
        ),

        'pageNumber', p_page,
        'pageSize', p_size,
        'totalPages', v_total_pages,
        'totalCount', v_total_count
    );
END;
$function$
;
