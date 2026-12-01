-- DROP FUNCTION public.requests_actionables_validations();

CREATE OR REPLACE FUNCTION public.requests_actionables_validations()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_json              jsonb;

    v_request_id        bigint;
    v_module            text;
    v_status            text;

    v_action_name       text;
    v_action_category   text;
    v_action_def        jsonb;
    v_action_source     text;

    v_allowed           boolean;

BEGIN

    ------------------------------------------------------------------
    -- 0) MANDATORY FIELD GUARDS
    ------------------------------------------------------------------

    -- Actionable name is always mandatory
    IF NEW.actionable_name IS NULL THEN
        RAISE EXCEPTION
            '❌ actionable_name is mandatory.';
    END IF;

    -- Actionable category is always mandatory
    IF NEW.actionable_category IS NULL THEN
        RAISE EXCEPTION
            '❌ actionable_category is mandatory.';
    END IF;


    ------------------------------------------------------------------
    -- Normalize actionable name and category
    ------------------------------------------------------------------

    v_action_name :=
        trim(NEW.actionable_name);

    v_action_category :=
        initcap(lower(trim(NEW.actionable_category)));


    ------------------------------------------------------------------
    -- 1) IMMUTABLE IDENTITY FIELDS (UPDATE ONLY)
    ------------------------------------------------------------------
    -- Once an actionable is created:
    --
    -- actionable_name     cannot change
    -- actionable_category cannot change
    -- request_subject     cannot change
    ------------------------------------------------------------------

    IF TG_OP = 'UPDATE' THEN

        IF NEW.actionable_name IS DISTINCT FROM OLD.actionable_name
           OR NEW.actionable_category IS DISTINCT FROM OLD.actionable_category
           OR NEW.request_subject IS DISTINCT FROM OLD.request_subject
        THEN
            RAISE EXCEPTION
                '❌ Actionable identity fields are immutable.';
        END IF;

    END IF;


    ------------------------------------------------------------------
    -- 2) LOAD AUTHORITATIVE WORKFLOW METADATA
    ------------------------------------------------------------------

    SELECT actionable_config
    INTO v_json
    FROM public.actionables_execution_metadata
    ORDER BY in_record_id DESC
    LIMIT 1;


    IF v_json IS NULL THEN
        RAISE EXCEPTION
            '❌ Workflow metadata not configured.';
    END IF;


    ------------------------------------------------------------------
    -- 3) FIND ACTIONABLE DEFINITION
    ------------------------------------------------------------------
    -- First:
    --
    -- Request
    --   └── Actionable
    --        └── <actionable_name>
    --
    -- If not found:
    --
    -- User
    --   └── Actionable
    --        └── <actionable_name>
    ------------------------------------------------------------------


    ------------------------------------------------------------------
    -- 3A) CHECK REQUEST-BASED ACTIONABLE
    ------------------------------------------------------------------

    v_action_def :=
        v_json
            -> 'Request'
            -> 'Actionable'
            -> v_action_name;


    IF v_action_def IS NOT NULL THEN

        --------------------------------------------------------------
        -- Actionable belongs to Request
        --------------------------------------------------------------

        v_action_source := 'Request';


        --------------------------------------------------------------
        -- Request-based actionable MUST have request_subject
        --------------------------------------------------------------

        IF NEW.request_subject IS NULL THEN
            RAISE EXCEPTION
                '❌ request_subject is mandatory for Request-based actionable "%".',
                v_action_name;
        END IF;


    ELSE

        ------------------------------------------------------------------
        -- 3B) CHECK USER-BASED ACTIONABLE
        ------------------------------------------------------------------

        v_action_def :=
            v_json
                -> 'User'
                -> 'Actionable'
                -> v_action_name;


        IF v_action_def IS NOT NULL THEN

            --------------------------------------------------------------
            -- Actionable belongs to User
            --------------------------------------------------------------

            v_action_source := 'User';

            --------------------------------------------------------------
            -- IMPORTANT:
            --
            -- User-based actionable can have:
            --
            -- request_subject = NULL
            --
            -- OR
            --
            -- request_subject = <request_id>
            --
            -- Therefore no mandatory request_subject validation here.
            --------------------------------------------------------------

        ELSE

            --------------------------------------------------------------
            -- Actionable does not exist in Request or User metadata
            --------------------------------------------------------------

            RAISE EXCEPTION
                '❌ Unknown actionable "%".',
                v_action_name;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- 4) FETCH REQUEST CONTEXT
    ------------------------------------------------------------------
    -- Request context is fetched only when request_subject is provided.
    --
    -- Request-based:
    --     request_subject is always present.
    --
    -- User-based:
    --     request_subject may or may not be present.
    ------------------------------------------------------------------

    IF NEW.request_subject IS NOT NULL THEN

        SELECT
            r.in_record_id,
            r.module,
            r.status
        INTO
            v_request_id,
            v_module,
            v_status
        FROM public.requests r
        WHERE r.in_record_id = NEW.request_subject;


        --------------------------------------------------------------
        -- Validate request exists
        --------------------------------------------------------------

        IF v_request_id IS NULL THEN
            RAISE EXCEPTION
                '❌ Invalid request_subject "%".',
                NEW.request_subject;
        END IF;


        --------------------------------------------------------------
        -- Normalize request module and status
        --------------------------------------------------------------

        v_module :=
            initcap(lower(trim(v_module)));

        v_status :=
            initcap(lower(trim(v_status)));

    END IF;


    ------------------------------------------------------------------
    -- 5) CATEGORY VALIDATION
    ------------------------------------------------------------------
    -- Validate that the provided actionable_category matches
    -- the category configured in metadata.
    ------------------------------------------------------------------

    IF initcap(lower(v_action_def ->> 'Category'))
       <> v_action_category
    THEN

        RAISE EXCEPTION
            '❌ Actionable "%" does not belong to category "%".',
            v_action_name,
            v_action_category;

    END IF;


    ------------------------------------------------------------------
    -- 6) INSERT-ONLY AUTHORIZATION
    ------------------------------------------------------------------
    -- Validate "Allowed On" only when request_subject exists.
    --
    -- Request actionable:
    --     Always validated because request_subject is mandatory.
    --
    -- User actionable with request_subject:
    --     Validated against request Module + Status.
    --
    -- User actionable without request_subject:
    --     Request-based Allowed On validation is skipped.
    ------------------------------------------------------------------

    IF TG_OP = 'INSERT'
       AND NEW.request_subject IS NOT NULL
    THEN

        SELECT EXISTS (

            SELECT 1

            FROM jsonb_array_elements(
                COALESCE(
                    v_action_def -> 'Allowed On',
                    '[]'::jsonb
                )
            ) allow

            WHERE
                initcap(lower(allow ->> 'Module')) = v_module

                AND EXISTS (

                    SELECT 1

                    FROM jsonb_array_elements_text(
                        COALESCE(
                            allow -> 'Statuses',
                            '[]'::jsonb
                        )
                    ) s(status)

                    WHERE
                        initcap(lower(s.status)) = v_status

                )

        )
        INTO v_allowed;


        --------------------------------------------------------------
        -- Module / Status combination is not allowed
        --------------------------------------------------------------

        IF NOT v_allowed THEN

            RAISE EXCEPTION
                '❌ Actionable "%" is not allowed for module "%" in status "%".',
                v_action_name,
                v_module,
                v_status;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- 7) RETURN VALIDATED ROW
    ------------------------------------------------------------------

    RETURN NEW;

END;
$function$
;
