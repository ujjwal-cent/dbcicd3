-- DROP FUNCTION public.ac_requests_rebuild_insert_permissions_on_status_change();

CREATE OR REPLACE FUNCTION public.ac_requests_rebuild_insert_permissions_on_status_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_master_table_id bigint;
BEGIN
    IF (
        OLD.status = 'Backlog'
        AND NEW.status = 'In Progress'
    ) OR (
        OLD.status = 'In Progress'
        AND NEW.status = 'Close'
    )
    THEN
        FOR v_master_table_id IN
            SELECT DISTINCT
                r3.ref_master_table_in_record_id_to
            FROM public.requests_sku_roles r2
            JOIN public.master_table_access_control_services_sku r3
                ON r2.ref_services_sku_roles_in_record_id =
                   r3.ref_services_sku_in_record_id
            WHERE r2.ref_requests_in_record_id = NEW.in_record_id
              AND r3.permission @>
                  ARRAY['Insert'::public.dropdown]
        LOOP
            PERFORM public.ac_rebuild_requests_insert_permissions_for_table(
                v_master_table_id
            );
        END LOOP;
    END IF;

    RETURN NEW;
END;
$function$
;
