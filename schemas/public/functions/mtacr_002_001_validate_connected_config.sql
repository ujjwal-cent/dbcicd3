-- DROP FUNCTION public.mtacr_002_001_validate_connected_config(record_id, record_id, record_id, bool);

CREATE OR REPLACE FUNCTION public.mtacr_002_001_validate_connected_config(p_ref_services_sku_in_record_id record_id, p_ref_master_table_in_record_id_to record_id, p_ref_master_node_in_record_id_from record_id, p_is_root boolean)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_connected_table_id public.record_id;
BEGIN

    /*
     * Validation applies only to NON-ROOT records.
     */
    IF p_is_root = false THEN

        /*
         * A non-root record must have a parent master node.
         */
        IF p_ref_master_node_in_record_id_from IS NULL THEN

            RAISE EXCEPTION
                'Invalid non-root access-control record: ref_master_node_in_record_id_from cannot be NULL. ref_services_sku_in_record_id = %, ref_master_table_in_record_id_to = %',
                p_ref_services_sku_in_record_id,
                p_ref_master_table_in_record_id_to
                USING ERRCODE = '23514';

        END IF;


        /*
         * Get the master table connected to the supplied master node.
         */
        SELECT mn.ref_master_table_in_record_id_connected
        INTO v_connected_table_id
        FROM public.master_node AS mn
        WHERE mn.in_record_id = p_ref_master_node_in_record_id_from;


        /*
         * Supplied master node must exist.
         */
        IF NOT FOUND THEN

            RAISE EXCEPTION
                'Invalid non-root access-control record: master_node % does not exist.',
                p_ref_master_node_in_record_id_from
                USING ERRCODE = '23503';

        END IF;


        /*
         * The target master table must be the table connected
         * to the supplied master node.
         */
        IF v_connected_table_id IS DISTINCT FROM
           p_ref_master_table_in_record_id_to THEN

            RAISE EXCEPTION
                'Invalid master access-control chain: master_node % is connected to master_table %, but ref_master_table_in_record_id_to is %. ref_services_sku_in_record_id = %',
                p_ref_master_node_in_record_id_from,
                v_connected_table_id,
                p_ref_master_table_in_record_id_to,
                p_ref_services_sku_in_record_id
                USING ERRCODE = '23514';

        END IF;

    END IF;

END;
$function$
;
