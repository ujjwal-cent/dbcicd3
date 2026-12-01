-- DROP FUNCTION public.mtacr_002_002_validate_allowed_node(record_id, record_id, record_id, bool);

CREATE OR REPLACE FUNCTION public.mtacr_002_002_validate_allowed_node(p_ref_services_sku_in_record_id record_id, p_ref_master_table_in_record_id_to record_id, p_ref_master_node_in_record_id_from record_id, p_is_root boolean)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
BEGIN

    /*
     * Only validate NON-ROOT records.
     */
    IF p_is_root = false THEN

        /*
         * Master node is mandatory for a non-root record.
         */
        IF p_ref_master_node_in_record_id_from IS NULL THEN

            RAISE EXCEPTION
                'Invalid non-root access-control record: ref_master_node_in_record_id_from cannot be NULL. ref_services_sku_in_record_id = %, ref_master_table_in_record_id_to = %',
                p_ref_services_sku_in_record_id,
                p_ref_master_table_in_record_id_to
                USING ERRCODE = '23514';

        END IF;


        /*
         * The node must be present in the allowed-node
         * configuration for the respective service SKU.
         *
         * IMPORTANT:
         *
         * p_ref_master_table_in_record_id_to is deliberately
         * NOT used in this WHERE condition.
         *
         * This exactly follows the supplied query.
         */
        IF NOT EXISTS
        (
            SELECT 1
            FROM public.master_table_access_control_services_sku AS m1

            INNER JOIN public.master_node AS n1
                ON m1.ref_master_table_in_record_id_to =
                   n1.ref_master_table_in_record_id

            WHERE m1.ref_services_sku_in_record_id =
                  p_ref_services_sku_in_record_id

              AND n1.in_record_id =
                  p_ref_master_node_in_record_id_from

              AND n1.node_data_type IN
                  (
                      'Many-One Lookup',
                      'One-Many Lookup',
                      'One-One Lookup'
                  )

              AND
                  (
                      n1.node_api_name ILIKE 'inv%'
                      OR
                      n1.node_api_name ILIKE 'ref%'
                  )
        )
        THEN

            RAISE EXCEPTION
                'Invalid master node % for ref_services_sku_in_record_id = %. The node is not present in the allowed-node configuration.',
                p_ref_master_node_in_record_id_from,
                p_ref_services_sku_in_record_id
                USING ERRCODE = '23514';

        END IF;

    END IF;

END;
$function$
;
