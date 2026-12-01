-- DROP FUNCTION public.role_actionables_validations();

CREATE OR REPLACE FUNCTION public.role_actionables_validations()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_json            jsonb;
    v_action_def      jsonb;
    v_expected_cat    text;
    v_scope           text;  -- 'Request' or 'User'
BEGIN
    ------------------------------------------------------------------
    -- 0) MANDATORY GUARDS
    ------------------------------------------------------------------
    IF NEW.actionable_name IS NULL THEN
        RAISE EXCEPTION '❌ actionable_name is mandatory.';
    END IF;

    IF NEW.actionable_category IS NULL THEN
        RAISE EXCEPTION '❌ actionable_category is mandatory.';
    END IF;

    ------------------------------------------------------------------
    -- 1) LOAD AUTHORITATIVE METADATA
    ------------------------------------------------------------------
    SELECT actionable_config
      INTO v_json
      FROM public.actionables_execution_metadata
     ORDER BY in_record_id DESC
     LIMIT 1;

    IF v_json IS NULL THEN
        RAISE EXCEPTION '❌ Workflow metadata not configured.';
    END IF;


    ------------------------------------------------------------------
    -- 2) DETERMINE SCOPE FROM REFERENCES
    ------------------------------------------------------------------
    IF NEW.ref_requests_in_record_id IS NOT NULL
       AND NEW.ref_users_in_record_id_initiated_at IS NOT NULL THEN

        RAISE EXCEPTION
            '❌ Actionable cannot reference both a request and a user.';

    ELSIF NEW.ref_requests_in_record_id IS NOT NULL THEN

        v_scope := 'Request';

    ELSIF NEW.ref_users_in_record_id_initiated_at IS NOT NULL THEN

        v_scope := 'User';

    ELSE

        RAISE EXCEPTION
            '❌ Actionable must reference either a request or a user.';

    END IF;

	------------------------------------------------------------------
	-- 3) LOAD ACTIONABLE METADATA FOR THE RESOLVED SCOPE
	------------------------------------------------------------------
	IF v_scope = 'Request' THEN
	
	    v_action_def :=
	        v_json
	        -> 'Request'
	        -> 'Actionable'
	        -> NEW.actionable_name;
	
	ELSE
	
	    v_action_def :=
	        v_json
	        -> 'User'
	        -> 'Actionable'
	        -> NEW.actionable_name;
	
	END IF;
	
	IF v_action_def IS NULL THEN
	    RAISE EXCEPTION
	        '❌ Unknown % actionable "%".',
	        v_scope,
	        NEW.actionable_name;
	END IF;

	------------------------------------------------------------------
	-- 4) SCOPE VALIDATION
	------------------------------------------------------------------
	IF v_scope = 'Request' THEN
	
	    IF NEW.ref_requests_in_record_id IS NULL THEN
	        RAISE EXCEPTION
	            '❌ Request actionable "%" must reference a request.',
	            NEW.actionable_name;
	    END IF;
	
	ELSE
	
	    IF NEW.ref_users_in_record_id_initiated_at IS NULL THEN
	        RAISE EXCEPTION
	            '❌ User actionable "%" must reference a user.',
	            NEW.actionable_name;
	    END IF;
	
	END IF;

    ------------------------------------------------------------------
    -- 4) AUTHORITATIVE CATEGORY VALIDATION
    ------------------------------------------------------------------

    v_expected_cat := v_action_def ->> 'Category';

    IF v_expected_cat IS NULL THEN
        RAISE EXCEPTION
            '❌ Actionable "%" is misconfigured (missing Category in metadata).',
            NEW.actionable_name;
    END IF;

    IF trim(v_expected_cat) <> trim(NEW.actionable_category) THEN
        RAISE EXCEPTION
            '❌ Actionable "%" belongs to category "%", not "%".',
            NEW.actionable_name,
            v_expected_cat,
            NEW.actionable_category;
    END IF;

    ------------------------------------------------------------------
    -- 5) IMMUTABILITY GUARDS
    ------------------------------------------------------------------
    IF TG_OP = 'UPDATE' THEN
        IF NEW.actionable_name     IS DISTINCT FROM OLD.actionable_name
        OR NEW.actionable_category IS DISTINCT FROM OLD.actionable_category
        OR NEW.created_by          IS DISTINCT FROM OLD.created_by
        THEN
            RAISE EXCEPTION
                '❌ Actionable identity fields are immutable.';
        END IF;
    END IF;

    RETURN NEW;
END;
$function$
;
