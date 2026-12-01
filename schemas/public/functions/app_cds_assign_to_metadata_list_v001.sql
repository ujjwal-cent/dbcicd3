-- DROP FUNCTION public.app_cds_assign_to_metadata_list_v001(int8, int4, int4, text, text, int4);

CREATE OR REPLACE FUNCTION public.app_cds_assign_to_metadata_list_v001(p_request_id bigint DEFAULT NULL::bigint, p_page integer DEFAULT 0, p_size integer DEFAULT 10, p_query text DEFAULT NULL::text, p_actionable_type text DEFAULT NULL::text, p_step_number integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET row_security TO 'off'
AS $function$

DECLARE
    v_config              jsonb;
    v_actionable_config   jsonb;
    v_step_config         jsonb;
    v_step_type           text;
    v_step_owner_rule     text;
    v_content             jsonb;
BEGIN

    ------------------------------------------------------------------
    -- NORMALIZE INPUT
    ------------------------------------------------------------------
    p_page := GREATEST(COALESCE(p_page, 0), 0);
    p_size := GREATEST(COALESCE(p_size, 10), 1);

    p_query :=
        NULLIF(TRIM(p_query), '');

    p_actionable_type :=
        NULLIF(TRIM(p_actionable_type), '');


    ------------------------------------------------------------------
    -- VALIDATE REQUEST ID
    ------------------------------------------------------------------
    IF p_request_id IS NULL THEN
        RAISE EXCEPTION
            'requestId is mandatory.'
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- VALIDATE ACTIONABLE TYPE
    -- Only these two actionables are supported by this API.
    ------------------------------------------------------------------
    IF p_actionable_type IS NULL THEN
        RAISE EXCEPTION
            'actionableType is mandatory.'
            USING ERRCODE = '22023';
    END IF;

    IF LOWER(TRIM(p_actionable_type)) NOT IN (
        'requirement gathering',
        'documentation'
    ) THEN
        RAISE EXCEPTION
            'Unsupported actionableType "%". Only "Requirement Gathering" and "Documentation" are supported.',
            p_actionable_type
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- VALIDATE STEP NUMBER
    ------------------------------------------------------------------
    IF p_step_number IS NULL
       OR p_step_number < 1 THEN

        RAISE EXCEPTION
            'stepNumber must be greater than or equal to 1.'
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- REQUEST MUST EXIST
    ------------------------------------------------------------------
    IF NOT EXISTS (
        SELECT 1
        FROM public.requests r
        WHERE r.in_record_id = p_request_id
    ) THEN
        RAISE EXCEPTION
            'Request % does not exist.',
            p_request_id
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- INPUT REQUEST STATUS VALIDATION
    --
    -- The supplied request must be in one of:
    --   Open
    --   Pause
    --   In Progress
    --
    -- If not, there are no possible assignments.
    ------------------------------------------------------------------
    IF NOT EXISTS (
        SELECT 1
        FROM public.requests r
        WHERE r.in_record_id = p_request_id
          AND LOWER(TRIM(r.status::text)) IN (
              'open',
              'pause',
              'in progress'
          )
    ) THEN
        RETURN '[]'::jsonb;
    END IF;


    ------------------------------------------------------------------
    -- GET LATEST ACTIONABLE EXECUTION METADATA
    ------------------------------------------------------------------
    SELECT aem.actionable_config
      INTO v_config
      FROM public.actionables_execution_metadata aem
     ORDER BY aem.in_record_id DESC
     LIMIT 1;

    IF v_config IS NULL THEN
        RAISE EXCEPTION
            'Actionables execution metadata is not configured.'
            USING ERRCODE = '23514';
    END IF;


    ------------------------------------------------------------------
    -- GET ACTIONABLE CONFIGURATION
    --
    -- Metadata path:
    -- Request
    --   -> Actionable
    --      -> Requirement Gathering / Documentation
    ------------------------------------------------------------------
    v_actionable_config :=
        v_config
            -> 'Request'
            -> 'Actionable'
            -> p_actionable_type;


    ------------------------------------------------------------------
    -- CASE-INSENSITIVE ACTIONABLE NAME FALLBACK
    ------------------------------------------------------------------
    IF v_actionable_config IS NULL THEN

        SELECT x.value
          INTO v_actionable_config
          FROM jsonb_each(
              COALESCE(
                  v_config -> 'Request' -> 'Actionable',
                  '{}'::jsonb
              )
          ) x
         WHERE LOWER(TRIM(x.key)) =
               LOWER(TRIM(p_actionable_type))
         LIMIT 1;

    END IF;


    ------------------------------------------------------------------
    -- ACTIONABLE CONFIGURATION MUST EXIST
    ------------------------------------------------------------------
    IF v_actionable_config IS NULL THEN
        RAISE EXCEPTION
            'Actionable "%" is not configured in execution metadata.',
            p_actionable_type
            USING ERRCODE = '23514';
    END IF;


    ------------------------------------------------------------------
    -- GET STEP CONFIGURATION
    ------------------------------------------------------------------
    v_step_config :=
        v_actionable_config
            -> 'Steps'
            -> (p_step_number::text);


    ------------------------------------------------------------------
    -- STEP MUST EXIST IN METADATA
    ------------------------------------------------------------------
    IF v_step_config IS NULL THEN
        RAISE EXCEPTION
            'Step % is not configured for actionable "%".',
            p_step_number,
            p_actionable_type
            USING ERRCODE = '23514';
    END IF;


    ------------------------------------------------------------------
    -- DERIVE STEP TYPE FROM METADATA
    ------------------------------------------------------------------
    v_step_type :=
        NULLIF(
            TRIM(v_step_config ->> 'Step Type'),
            ''
        );

    IF v_step_type IS NULL THEN
        RAISE EXCEPTION
            'Step % of actionable "%" does not have Step Type configured.',
            p_step_number,
            p_actionable_type
            USING ERRCODE = '23514';
    END IF;


    ------------------------------------------------------------------
    -- DERIVE STEP OWNER RULE FROM METADATA
    ------------------------------------------------------------------
    v_step_owner_rule :=
        NULLIF(
            TRIM(v_step_config ->> 'Step Owner'),
            ''
        );

    IF v_step_owner_rule IS NULL THEN
        RAISE EXCEPTION
            'Step % of actionable "%" does not have Step Owner configured.',
            p_step_number,
            p_actionable_type
            USING ERRCODE = '23514';
    END IF;


    ------------------------------------------------------------------
    -- BUILD POSSIBLE CANDIDATE REQUESTS
    --
    -- The API does NOT look at existing actionables/actionable steps.
    -- It determines which request owners can be assigned based on
    -- the Step Owner rule from metadata.
    ------------------------------------------------------------------
    WITH hierarchy AS (

        SELECT h.*
        FROM public.chat_groups_requests_hierarchy_all_modules_v4(
            p_request_id
        ) h

    ),

    candidate_requests AS (

        ----------------------------------------------------------------
        -- REQUEST OWNER
        --
        -- Candidate = current/input request itself.
        ----------------------------------------------------------------
        SELECT
            r.in_record_id AS candidate_request_id

        FROM public.requests r

        WHERE LOWER(TRIM(v_step_owner_rule))
                  = 'request owner'

          AND r.in_record_id = p_request_id


        UNION


        ----------------------------------------------------------------
        -- ANY PARENT REQUEST
        --
        -- Candidate = every parent request returned by hierarchy.
        ----------------------------------------------------------------
        SELECT
            p.parent_request_id AS candidate_request_id

        FROM hierarchy h

        CROSS JOIN LATERAL unnest(
            COALESCE(
                h.all_parents,
                ARRAY[]::bigint[]
            )
        ) AS p(parent_request_id)

        WHERE LOWER(TRIM(v_step_owner_rule))
                  = 'any parent request'


        UNION


        ----------------------------------------------------------------
        -- IMMEDIATE PARENT REQUEST OWNER
        --
        -- all_parents is ordered from root toward the immediate
        -- parent, therefore the last element is the immediate parent.
        ----------------------------------------------------------------
        SELECT
            h.all_parents[
                cardinality(h.all_parents)
            ] AS candidate_request_id

        FROM hierarchy h

        WHERE LOWER(TRIM(v_step_owner_rule))
                  = 'immediate parent request owner'

          AND cardinality(h.all_parents) > 0


        UNION


        ----------------------------------------------------------------
        -- IMMEDIATE CHILD REQUEST OWNER
        ----------------------------------------------------------------
        SELECT
            c.child_request_id AS candidate_request_id

        FROM hierarchy h

        CROSS JOIN LATERAL unnest(
            COALESCE(
                h.immediate_children,
                ARRAY[]::bigint[]
            )
        ) AS c(child_request_id)

        WHERE LOWER(TRIM(v_step_owner_rule))
                  = 'immediate child request owner'
    ),


    ------------------------------------------------------------------
    -- GET CANDIDATE REQUEST DATA
    ------------------------------------------------------------------
    candidate_data AS (

        SELECT DISTINCT
            cr.candidate_request_id AS request_id,

            r.summary::text AS summary,

            ----------------------------------------------------------------
            -- USE gen_full_name DIRECTLY FROM USERS TABLE
            ----------------------------------------------------------------
            u.gen_full_name::text AS owner

        FROM candidate_requests cr

        JOIN public.requests r
          ON r.in_record_id =
             cr.candidate_request_id

        JOIN public.users u
          ON u.in_record_id =
             r.ref_users_in_record_id_owner

        WHERE r.ref_users_in_record_id_owner IS NOT NULL


          ----------------------------------------------------------------
          -- POSSIBLE CANDIDATE REQUEST STATUS
          --
          -- Only requests having one of these statuses can be returned:
          --   Open
          --   Pause
          --   In Progress
          ----------------------------------------------------------------
          AND LOWER(TRIM(r.status::text)) IN (
              'open',
              'pause',
              'in progress'
          )


          ----------------------------------------------------------------
          -- SEARCH
          --
          -- Query can match:
          --   1. Owner full name
          --   2. Request summary
          --   3. Request ID
          ----------------------------------------------------------------
          AND (
              p_query IS NULL

              -- Owner
              OR LOWER(
                  COALESCE(
                      u.gen_full_name::text,
                      ''
                  )
              ) LIKE '%' || LOWER(p_query) || '%'

              -- Summary
              OR LOWER(
                  COALESCE(
                      r.summary::text,
                      ''
                  )
              ) LIKE '%' || LOWER(p_query) || '%'

              -- Request ID
              OR r.in_record_id::text
                 LIKE '%' || p_query || '%'
          )
    ),


    ------------------------------------------------------------------
    -- NUMBER RESULTS FOR ZERO-BASED PAGINATION
    ------------------------------------------------------------------
    numbered AS (

        SELECT
            cd.request_id,
            cd.summary,
            cd.owner,

            ROW_NUMBER() OVER (
                ORDER BY
                    cd.owner,
                    cd.request_id
            ) AS rn

        FROM candidate_data cd
    )


    ------------------------------------------------------------------
    -- RETURN ONLY JSON ARRAY
    ------------------------------------------------------------------
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'requestId', n.request_id,
                'summary',   n.summary,
                'owner',     n.owner
            )
            ORDER BY
                n.owner,
                n.request_id
        ),
        '[]'::jsonb
    )
    INTO v_content

    FROM numbered n

    WHERE n.rn > (p_page * p_size)

      AND n.rn <= ((p_page + 1) * p_size);


    ------------------------------------------------------------------
    -- FINAL RESPONSE
    ------------------------------------------------------------------
    RETURN v_content;

END;
$function$
;
