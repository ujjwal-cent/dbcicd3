-- DROP FUNCTION public.pg_visibility_map_summary(in regclass, out int8, out int8);

CREATE OR REPLACE FUNCTION public.pg_visibility_map_summary(regclass, OUT all_visible bigint, OUT all_frozen bigint)
 RETURNS record
 LANGUAGE c
 STRICT
AS '$libdir/pg_visibility', $function$pg_visibility_map_summary$function$
;
