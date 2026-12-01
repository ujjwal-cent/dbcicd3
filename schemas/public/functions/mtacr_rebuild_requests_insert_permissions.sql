-- DROP FUNCTION public.mtacr_rebuild_requests_insert_permissions();

CREATE OR REPLACE FUNCTION public.mtacr_rebuild_requests_insert_permissions()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
BEGIN

    ------------------------------------------------------------------
    -- INSERT
    ------------------------------------------------------------------
    IF TG_OP = 'INSERT' THEN

        PERFORM public.ac_rebuild_requests_insert_permissions_for_table(
            NEW.ref_master_table_in_record_id_to::bigint
        );

        RETURN NEW;

    ------------------------------------------------------------------
    -- DELETE
    ------------------------------------------------------------------
    ELSIF TG_OP = 'DELETE' THEN

        PERFORM public.ac_rebuild_requests_insert_permissions_for_table(
            OLD.ref_master_table_in_record_id_to::bigint
        );

        RETURN OLD;

    ------------------------------------------------------------------
    -- UPDATE
    ------------------------------------------------------------------
    ELSIF TG_OP = 'UPDATE' THEN

        -- Rebuild OLD table if the target table changed
        IF OLD.ref_master_table_in_record_id_to IS DISTINCT FROM
           NEW.ref_master_table_in_record_id_to THEN

            PERFORM public.ac_rebuild_requests_insert_permissions_for_table(
                OLD.ref_master_table_in_record_id_to::bigint
            );

        END IF;

        -- Rebuild NEW table
        PERFORM public.ac_rebuild_requests_insert_permissions_for_table(
            NEW.ref_master_table_in_record_id_to::bigint
        );

        RETURN NEW;

    END IF;

    RETURN NULL;

END;
$function$
;
