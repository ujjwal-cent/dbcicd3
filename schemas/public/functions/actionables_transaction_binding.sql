-- DROP FUNCTION public.actionables_transaction_binding();

CREATE OR REPLACE FUNCTION public.actionables_transaction_binding()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
    v_key      text;
    v_payload  jsonb;
    v_existing text;
BEGIN
    ------------------------------------------------------------------
    -- Bind ONLY on transition → Complete
    ------------------------------------------------------------------
    IF TG_OP <> 'UPDATE'
       OR NEW.actionable_status IS DISTINCT FROM 'Complete'
       OR OLD.actionable_status = 'Complete'
    THEN
        RETURN NEW;
    END IF;


    ------------------------------------------------------------------
    -- Mandatory completion fields
    ------------------------------------------------------------------
    IF NEW.completed_by IS NULL THEN
        RAISE EXCEPTION
            'Cannot bind actionable %. completed_by is NULL.',
            NEW.in_record_id
            USING ERRCODE = 'P0001';
    END IF;

    IF NEW.actionable_completion_time IS NULL THEN
        RAISE EXCEPTION
            'Cannot bind actionable %. completion_time is NULL.',
            NEW.in_record_id
            USING ERRCODE = 'P0001';
    END IF;


    ------------------------------------------------------------------
    -- User actionables do not participate in request binding
    ------------------------------------------------------------------
    IF NEW.ref_users_in_record_id_initiated_at IS NOT NULL THEN
        RETURN NEW;
    END IF;


    ------------------------------------------------------------------
    -- If there is no request, nothing to bind
    ------------------------------------------------------------------
    IF NEW.ref_requests_in_record_id IS NULL THEN
        RETURN NEW;
    END IF;


    ------------------------------------------------------------------
    -- Canonical binding key
    ------------------------------------------------------------------
    v_key :=
        public.cns_actionable_binding_key(
            NEW.actionable_category,
            NEW.actionable_name
        );


    ------------------------------------------------------------------
    -- Build payload
    ------------------------------------------------------------------
    v_payload :=
        jsonb_build_object(
            'actionable_id', NEW.in_record_id,
            'request_id',    NEW.ref_requests_in_record_id,
            'completed_by',  NEW.completed_by,
            'completed_at',  NEW.actionable_completion_time
        );


    ------------------------------------------------------------------
    -- Idempotent binding
    -- Treat NULL and empty string as unbound
    ------------------------------------------------------------------
    v_existing := current_setting(v_key, true);

    IF v_existing IS NULL OR btrim(v_existing) = '' THEN
        PERFORM set_config(
            v_key,
            v_payload::text,
            true
        );
    END IF;


    ------------------------------------------------------------------
    -- Trigger must return NEW
    ------------------------------------------------------------------
    RETURN NEW;

END;
$function$
;
