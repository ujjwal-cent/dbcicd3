-- DROP FUNCTION public.master_table_001_sync_wrapper();

CREATE OR REPLACE FUNCTION public.master_table_001_sync_wrapper()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    NEW.table_slug :=
        public.master_table_001_001_set_table_slug(
            NEW.table_api_name,
            NEW.table_slug
        );

    RETURN NEW;
END;
$function$
;
