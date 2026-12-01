-- DROP FUNCTION public.mtacr_001_002_validate_second_non_root_row(record_id, bool, _dropdown, record_id);

CREATE OR REPLACE FUNCTION public.mtacr_001_002_validate_second_non_root_row(p_ref_services_sku_in_record_id record_id, p_is_root boolean, p_permission dropdown[], p_ref_master_node_in_record_id_from record_id)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_non_root_count integer;
    v_root_acl_id public.record_id;
    v_root_node_count integer;
    v_required_node_permission text;
    v_node_acl_exists boolean;
BEGIN

    /*
     * Only validate NON-ROOT rows.
     */
    IF p_is_root = FALSE THEN

        /*
         * Count existing NON-ROOT rows for this Service SKU.
         *
         * 0 existing non-root rows means:
         * current INSERT = SECOND ROW overall.
         */
        SELECT COUNT(*)
        INTO v_non_root_count
        FROM public.master_table_access_control_services_sku
        WHERE ref_services_sku_in_record_id =
              p_ref_services_sku_in_record_id
          AND is_root = FALSE;


        /*
         * Current row is the FIRST NON-ROOT row.
         */
        IF v_non_root_count = 0 THEN

            /*
             * Find ROOT ACL.
             */
            SELECT m1.in_record_id
            INTO v_root_acl_id
            FROM public.master_table_access_control_services_sku m1
            WHERE m1.ref_services_sku_in_record_id =
                  p_ref_services_sku_in_record_id
              AND m1.is_root = TRUE
            LIMIT 1;


            /*
             * ROOT ACL must exist.
             */
            IF v_root_acl_id IS NULL THEN
                RAISE EXCEPTION
                    'Cannot add second row for ref_services_sku_in_record_id %. Root ACL does not exist.',
                    p_ref_services_sku_in_record_id
                USING ERRCODE = '23514';
            END IF;


            /*
             * Count nodes attached to ROOT ACL.
             *
             * Root ACL:
             * master_table_access_control_services_sku.in_record_id
             *
             * Node ACL:
             * master_node_access_control_services_sku.
             * ref_master_table_access_control_services_sku_in_record_id
             */
            SELECT COUNT(*)
            INTO v_root_node_count
            FROM public.master_node_access_control_services_sku n1
            WHERE n1.ref_master_table_access_control_services_sku_in_record_id =
                  v_root_acl_id;


            /*
             * ROOT must have MORE THAN 1 node.
             */
            IF v_root_node_count <= 1 THEN

                RAISE EXCEPTION
                    'Cannot add second row for ref_services_sku_in_record_id %. Root ACL ID % must have more than 1 node. Current root node count: %.',
                    p_ref_services_sku_in_record_id,
                    v_root_acl_id,
                    v_root_node_count
                USING ERRCODE = '23514';

            END IF;


            /*
             * Determine required node permission.
             *
             * SELECT
             *      -> Read
             *
             * INSERT / UPDATE / DELETE
             *      -> Read + Write
             */
            IF p_permission <@ ARRAY[
                'Select'::public.dropdown
            ] THEN

                v_required_node_permission := 'Read';

            ELSIF p_permission && ARRAY[
                'Insert'::public.dropdown,
                'Update'::public.dropdown,
                'Delete'::public.dropdown
            ] THEN

                v_required_node_permission := 'Read + Write';

            ELSE

                RAISE EXCEPTION
                    'Invalid permission configuration for second row: %',
                    p_permission
                USING ERRCODE = '23514';

            END IF;


            /*
             * Validate the FROM node.
             *
             * The second-row FROM node must exist as a TO node
             * under the ROOT ACL.
             */
            IF p_ref_master_node_in_record_id_from IS NULL THEN

                RAISE EXCEPTION
                    'Cannot add second row for ref_services_sku_in_record_id %. ref_master_node_in_record_id_from is required.',
                    p_ref_services_sku_in_record_id
                USING ERRCODE = '23514';

            END IF;


            /*
             * SELECT requires READ.
             *
             * INSERT / UPDATE / DELETE requires READ + WRITE.
             */
            IF v_required_node_permission = 'Read' THEN

                SELECT EXISTS (
                    SELECT 1
                    FROM public.master_node_access_control_services_sku n2
                    WHERE n2.ref_master_table_access_control_services_sku_in_record_id =
                          v_root_acl_id
                      AND n2.ref_master_node_in_record_id_to =
                          p_ref_master_node_in_record_id_from
                      AND 'Read'::public.dropdown = ANY(n2.permission)
                )
                INTO v_node_acl_exists;

            ELSE

                SELECT EXISTS (
                    SELECT 1
                    FROM public.master_node_access_control_services_sku n2
                    WHERE n2.ref_master_table_access_control_services_sku_in_record_id =
                          v_root_acl_id
                      AND n2.ref_master_node_in_record_id_to =
                          p_ref_master_node_in_record_id_from
                      AND 'Read'::public.dropdown = ANY(n2.permission)
                      AND 'Write'::public.dropdown = ANY(n2.permission)
                )
                INTO v_node_acl_exists;

            END IF;


            /*
             * Required node permission does not exist.
             */
            IF NOT v_node_acl_exists THEN

                RAISE EXCEPTION
                    'Cannot add second row for ref_services_sku_in_record_id %. FROM node % does not have required % permission under root ACL %.',
                    p_ref_services_sku_in_record_id,
                    p_ref_master_node_in_record_id_from,
                    v_required_node_permission,
                    v_root_acl_id
                USING ERRCODE = '23514';

            END IF;

        END IF;

    END IF;

END;
$function$
;
