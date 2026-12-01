-- DROP FUNCTION public.pg_truncate_visibility_map(regclass);

CREATE OR REPLACE FUNCTION public.pg_truncate_visibility_map(regclass)
 RETURNS void
 LANGUAGE c
 STRICT
AS '$libdir/pg_visibility', $function$pg_truncate_visibility_map$function$
;
