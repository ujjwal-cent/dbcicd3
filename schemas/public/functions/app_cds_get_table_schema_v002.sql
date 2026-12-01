-- DROP FUNCTION public.app_cds_get_table_schema_v002(text, uuid, int8);

CREATE OR REPLACE FUNCTION public.app_cds_get_table_schema_v002(p_table_api_name text, p_user_uuid uuid, p_request_id bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$

DECLARE
    v_table_id bigint;
    v_table_access_control_id bigint;
    v_services_sku_role_id bigint;

BEGIN


    -- Validate input application user
    IF p_user_uuid IS NULL
       OR NOT EXISTS (
           SELECT 1
           FROM public.users u
           WHERE u.user_id = p_user_uuid
       )
    THEN
        RAISE EXCEPTION
            'CDS application user "%" is not valid or does not exist',
            p_user_uuid;
    END IF;

    /*
     * ============================================================
     * 1. Resolve requested table
     * ============================================================
     */

    SELECT mt.in_record_id
    INTO v_table_id
    FROM public.master_table mt
    WHERE mt.table_api_name = p_table_api_name
      AND COALESCE(mt.admin_restricted, false) = false
      AND mt."schema" <> 'workflow';

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Table "%" not found or is not accessible',
            p_table_api_name;
    END IF;

    IF p_request_id IS NOT NULL THEN

    IF NOT EXISTS (
        SELECT 1
        FROM public.requests r
        WHERE r.in_record_id = p_request_id
          AND r.status = 'In Progress'
    ) THEN

        RAISE EXCEPTION
            'Request "%" does not exist or is not In Progress',
            p_request_id;

    END IF;


        SELECT rsr.ref_services_sku_roles_in_record_id
        INTO v_services_sku_role_id
        FROM public.requests_sku_roles rsr
        WHERE rsr.ref_requests_in_record_id = p_request_id
        ORDER BY rsr.in_record_id
        LIMIT 1;

        IF NOT FOUND THEN
            RAISE EXCEPTION
                'No SKU role found for request "%"',
                p_request_id;
        END IF;


        /*
         * ========================================================
         * 3. REQUEST/SKU BASED SCHEMA
         * ========================================================
         */

        RETURN (
            SELECT jsonb_build_object(
                'id', mt.in_record_id,
                'name', mt.table_name,
                'apiName', mt.table_api_name,
                'permissions',
                COALESCE(
                    (
                        SELECT jsonb_agg(
                            DISTINCT to_jsonb(permission_value)
                        )
                        FROM public.master_table_access_control_services_sku mtacsku
                        CROSS JOIN LATERAL unnest(
                            mtacsku.permission
                        ) AS p(permission_value)
                        WHERE mtacsku.ref_services_sku_in_record_id = v_services_sku_role_id
                          AND mtacsku.ref_master_table_in_record_id_to = mt.in_record_id
                    ),
                    '[]'::jsonb
                ),

                'columns',
                COALESCE(
                    (
                        SELECT jsonb_agg(
                            jsonb_build_object(

                                'apiName', mn.node_api_name,
                                'label', mn.node_label,
                                'dataType', mn.node_data_type,
                                'nullable', mn.is_mandatory,
                                'permissions',
                                COALESCE(
                                    (
                                        SELECT jsonb_agg(
                                            DISTINCT
                                            to_jsonb(permission_value)
                                        )
                                        FROM public.master_node_access_control_services_sku mnacu
                                        CROSS JOIN LATERAL unnest(
                                            mnacu.permission
                                        ) AS p(permission_value)

                                        INNER JOIN public.master_table_access_control_services_sku mtacsku
                                            ON mtacsku.in_record_id = mnacu.ref_master_table_access_control_services_sku_in_record_id
                                        WHERE mnacu.ref_master_node_in_record_id_to = mn.in_record_id
                                          AND mtacsku.ref_services_sku_in_record_id = v_services_sku_role_id
                                          AND mtacsku.ref_master_table_in_record_id_to = mt.in_record_id
                                    ),
                                    '[]'::jsonb
                                )

                            )
                            ORDER BY mn.node_sequence_number
                        )

                        FROM public.master_node mn

                        WHERE mn.ref_master_table_in_record_id =
                              mt.in_record_id
                          AND mn.node_data_type NOT IN ('Attachment')
                          AND EXISTS (
                              SELECT 1
                              FROM public.master_node_access_control_services_sku mnacu
                              INNER JOIN public.master_table_access_control_services_sku mtacsku
                                  ON mtacsku.in_record_id = mnacu.ref_master_table_access_control_services_sku_in_record_id
                              WHERE mnacu.ref_master_node_in_record_id_to = mn.in_record_id
                                AND mtacsku.ref_services_sku_in_record_id = v_services_sku_role_id
                                AND mtacsku.ref_master_table_in_record_id_to = mt.in_record_id
                          )
                    ),
                    '[]'::jsonb
                )

            )
            FROM public.master_table mt
            WHERE mt.in_record_id = v_table_id
        );

    END IF;


    /*
     * ============================================================
     * 4. USERS ACL CONTEXT
     *
     * p_request_id IS NULL
     * ============================================================
     */

    SELECT tacu.in_record_id
    INTO v_table_access_control_id
    FROM public.master_table_access_control_users tacu
    WHERE tacu.ref_master_table_in_record_id_to = v_table_id
    ORDER BY
        tacu.is_root DESC,
        tacu.in_record_id
    LIMIT 1;


    /*
     * ============================================================
     * 5. USER-BASED SCHEMA
     * ============================================================
     */

    RETURN (
        SELECT jsonb_build_object(

            'id', mt.in_record_id,
            'name', mt.table_name,
            'apiName', mt.table_api_name,
            'permissions',
            COALESCE(
                (
                    SELECT to_jsonb(tacu.permission)
                    FROM public.master_table_access_control_users tacu
                    WHERE tacu.in_record_id = v_table_access_control_id
                ),
                '[]'::jsonb
            ),

            'columns',
            COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(

                            'apiName', mn.node_api_name,
                            'label', mn.node_label,
                            'dataType', mn.node_data_type,
                            'nullable', mn.is_mandatory,
                            'permissions',
                            COALESCE(
                                (
                                    SELECT to_jsonb(mnacu.permission)
                                    FROM public.master_node_access_control_users mnacu
                                    WHERE mnacu.ref_master_node_in_record_id_to = mn.in_record_id
                                      AND mnacu.ref_master_table_access_control_users_in_record_id = v_table_access_control_id
                                    LIMIT 1
                                ),
                                '[]'::jsonb
                            )

                        )
                        ORDER BY mn.node_sequence_number
                    )

                    FROM public.master_node mn
                    INNER JOIN public.master_node_access_control_users mnacu
                        ON mnacu.ref_master_node_in_record_id_to = mn.in_record_id
                       AND mnacu.ref_master_table_access_control_users_in_record_id = v_table_access_control_id
                    WHERE mn.ref_master_table_in_record_id = mt.in_record_id
                      AND mn.node_data_type NOT IN ('Attachment')
                ),
                '[]'::jsonb
            )

        )
        FROM public.master_table mt
        WHERE mt.in_record_id = v_table_id
    );

END;
$function$
;
