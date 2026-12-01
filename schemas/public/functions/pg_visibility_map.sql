-- DROP FUNCTION public.pg_visibility_map(in regclass, out int8, out bool, out bool);

CREATE OR REPLACE FUNCTION public.pg_visibility_map(regclass, OUT blkno bigint, OUT all_visible boolean, OUT all_frozen boolean)
 RETURNS SETOF record
 LANGUAGE c
 STRICT
AS '$libdir/pg_visibility', $function$pg_visibility_map_rel$function$
;
