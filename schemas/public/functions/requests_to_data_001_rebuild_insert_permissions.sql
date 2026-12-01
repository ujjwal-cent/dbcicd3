-- DROP FUNCTION public.requests_to_data_001_rebuild_insert_permissions();

CREATE OR REPLACE FUNCTION public.requests_to_data_001_rebuild_insert_permissions()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    r RECORD;
BEGIN

    ------------------------------------------------------------------
    -- INSERT
    ------------------------------------------------------------------
    IF TG_OP = 'INSERT' THEN

        FOR r IN
            SELECT DISTINCT
                m1.ref_master_table_in_record_id_to::bigint
                    AS master_table_id
            FROM public.requests_sku_roles r2
            JOIN public.master_table_access_control_services_sku m1
                ON m1.ref_services_sku_in_record_id =
                   r2.ref_services_sku_roles_in_record_id
            WHERE r2.ref_requests_in_record_id =
                  NEW.ref_requests_in_record_id
        LOOP

            PERFORM public.ac_rebuild_requests_insert_permissions_for_table(
                r.master_table_id
            );

        END LOOP;

        RETURN NEW;

    ------------------------------------------------------------------
    -- DELETE
    ------------------------------------------------------------------
    ELSIF TG_OP = 'DELETE' THEN

        FOR r IN
            SELECT DISTINCT
                m1.ref_master_table_in_record_id_to::bigint
                    AS master_table_id
            FROM public.requests_sku_roles r2
            JOIN public.master_table_access_control_services_sku m1
                ON m1.ref_services_sku_in_record_id =
                   r2.ref_services_sku_roles_in_record_id
            WHERE r2.ref_requests_in_record_id =
                  OLD.ref_requests_in_record_id
        LOOP

            PERFORM public.ac_rebuild_requests_insert_permissions_for_table(
                r.master_table_id
            );

        END LOOP;

        RETURN OLD;

    ------------------------------------------------------------------
    -- UPDATE
    ------------------------------------------------------------------
    ELSIF TG_OP = 'UPDATE' THEN

        /*
         * Rebuild OLD request's affected tables.
         */
        FOR r IN
            SELECT DISTINCT
                m1.ref_master_table_in_record_id_to::bigint
                    AS master_table_id
            FROM public.requests_sku_roles r2
            JOIN public.master_table_access_control_services_sku m1
                ON m1.ref_services_sku_in_record_id =
                   r2.ref_services_sku_roles_in_record_id
            WHERE r2.ref_requests_in_record_id =
                  OLD.ref_requests_in_record_id
        LOOP

            PERFORM public.ac_rebuild_requests_insert_permissions_for_table(
                r.master_table_id
            );

        END LOOP;

        /*
         * If request ID changed, rebuild NEW request's affected tables.
         */
        IF OLD.ref_requests_in_record_id IS DISTINCT FROM
           NEW.ref_requests_in_record_id THEN

            FOR r IN
                SELECT DISTINCT
                    m1.ref_master_table_in_record_id_to::bigint
                        AS master_table_id
                FROM public.requests_sku_roles r2
                JOIN public.master_table_access_control_services_sku m1
                    ON m1.ref_services_sku_in_record_id =
                       r2.ref_services_sku_roles_in_record_id
                WHERE r2.ref_requests_in_record_id =
                      NEW.ref_requests_in_record_id
            LOOP

                PERFORM public.ac_rebuild_requests_insert_permissions_for_table(
                    r.master_table_id
                );

            END LOOP;

        END IF;

        RETURN NEW;

    END IF;

    RETURN NULL;

END;
$function$
;
