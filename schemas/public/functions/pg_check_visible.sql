-- DROP FUNCTION public.pg_check_visible(in regclass, out tid);

CREATE OR REPLACE FUNCTION public.pg_check_visible(regclass, OUT t_ctid tid)
 RETURNS SETOF tid
 LANGUAGE c
 STRICT
AS '$libdir/pg_visibility', $function$pg_check_visible$function$
;
