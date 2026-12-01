-- DROP FUNCTION public.actionables_steps_002_wrapper_validations();

CREATE OR REPLACE FUNCTION public.actionables_steps_002_wrapper_validations()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN

    PERFORM public.actionables_steps_001_cancel_dependent_order(
        NEW.ref_actionables_in_record_id,
        NEW.step_no::integer,
        NEW.status
    );

    RETURN NEW;

END;
$function$
;
