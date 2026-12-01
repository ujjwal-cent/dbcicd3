-- DROP FUNCTION public.mtacr_001_003_validate_non_root_node_permission(record_id, bool, _dropdown, record_id);

CREATE OR REPLACE FUNCTION public.mtacr_001_003_validate_non_root_node_permission(p_ref_services_sku_in_record_id record_id, p_is_root boolean, p_permission dropdown[], p_ref_master_node_in_record_id_from record_id)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_required_permission TEXT;
    v_node_acl_exists BOOLEAN;
BEGIN

    /*
     * ROOT rows do not require NON-ROOT validation.
     */
    IF p_is_root THEN
        RETURN;
    END IF;


    /*
     * Permission mapping:
     *
     * {Select}
     *      -> Read
     *
     * {Insert}, {Update}, {Delete}
     * or any combination containing them
     *      -> Read + Write
     */

    IF p_permission <@ ARRAY['Select'::public.dropdown] THEN

        v_required_permission := 'Read';

    ELSIF p_permission &&
          ARRAY[
              'Insert'::public.dropdown,
              'Update'::public.dropdown,
              'Delete'::public.dropdown
          ]
    THEN

        v_required_permission := 'Read + Write';

    ELSE

        RAISE EXCEPTION
            'Invalid permission configuration for ref_services_sku_in_record_id %',
            p_ref_services_sku_in_record_id
            USING ERRCODE = '23514';

    END IF;


    /*
     * Validation logic:
     *
     * Current NEW row
     *      |
     *      | p_ref_master_node_in_record_id_from
     *      v
     * master_node n1
     *      |
     *      | ref_master_table_in_record_id
     *      v
     * MTACR m2
     *      |
     *      | m2.in_record_id
     *      v
     * master_node_access_control_services_sku n2
     *      |
     *      | ref_master_node_in_record_id_to
     *      v
     * FROM node
     *
     * IMPORTANT:
     * m2 is NOT required to be the current MTACR.
     */


    IF v_required_permission = 'Read' THEN

        SELECT EXISTS
        (
            SELECT 1
            FROM public.master_node n1

            JOIN public.master_table_access_control_services_sku m2
              ON m2.ref_master_table_in_record_id_to =
                 n1.ref_master_table_in_record_id

             AND m2.ref_services_sku_in_record_id =
                 p_ref_services_sku_in_record_id

            JOIN public.master_node_access_control_services_sku n2
              ON n2.ref_master_table_access_control_services_sku_in_record_id =
                 m2.in_record_id

             AND n2.ref_master_node_in_record_id_to =
                 p_ref_master_node_in_record_id_from

            WHERE n1.in_record_id =
                  p_ref_master_node_in_record_id_from

              AND 'Read'::public.dropdown =
                  ANY(n2.permission)
        )
        INTO v_node_acl_exists;


    ELSE

        SELECT EXISTS
        (
            SELECT 1
            FROM public.master_node n1

            JOIN public.master_table_access_control_services_sku m2
              ON m2.ref_master_table_in_record_id_to =
                 n1.ref_master_table_in_record_id

             AND m2.ref_services_sku_in_record_id =
                 p_ref_services_sku_in_record_id

            JOIN public.master_node_access_control_services_sku n2
              ON n2.ref_master_table_access_control_services_sku_in_record_id =
                 m2.in_record_id

             AND n2.ref_master_node_in_record_id_to =
                 p_ref_master_node_in_record_id_from

            WHERE n1.in_record_id =
                  p_ref_master_node_in_record_id_from

              AND 'Read'::public.dropdown =
                  ANY(n2.permission)

              AND 'Write'::public.dropdown =
                  ANY(n2.permission)
        )
        INTO v_node_acl_exists;

    END IF;


    /*
     * Raise validation error if required node ACL does not exist.
     */

    IF NOT v_node_acl_exists THEN

        RAISE EXCEPTION
            'Invalid non-root access-control row for ref_services_sku_in_record_id %. FROM node % is not present in the FROM node table MTACR node ACL with % permission.',
            p_ref_services_sku_in_record_id,
            p_ref_master_node_in_record_id_from,
            v_required_permission
            USING ERRCODE = '23514';

    END IF;

END;
$function$
;
