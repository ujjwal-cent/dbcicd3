-- DROP FUNCTION public.pg_visibility(in regclass, out int8, out bool, out bool, out bool);

CREATE OR REPLACE FUNCTION public.pg_visibility(regclass, OUT blkno bigint, OUT all_visible boolean, OUT all_frozen boolean, OUT pd_all_visible boolean)
 RETURNS SETOF record
 LANGUAGE c
 STRICT
AS '$libdir/pg_visibility', $function$pg_visibility_rel$function$
;
