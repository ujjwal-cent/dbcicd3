-- DROP FUNCTION public.master_table_001_001_set_table_slug(in table_or_node_api_name, inout slug);

CREATE OR REPLACE FUNCTION public.master_table_001_001_set_table_slug(p_table_api_name table_or_node_api_name, INOUT p_table_slug slug)
 RETURNS slug
 LANGUAGE plpgsql
AS $function$
BEGIN
    p_table_slug :=
        lower(replace(btrim(p_table_api_name::text), '_', '-'))::public.slug;
END;
$function$
;
