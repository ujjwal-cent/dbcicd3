-- DROP FUNCTION public.app_cds_assign_to_metadata_list_v002(int8, int4, int4, text, text);

CREATE OR REPLACE FUNCTION public.app_cds_assign_to_metadata_list_v002(p_request_id bigint DEFAULT NULL::bigint, p_page integer DEFAULT 0, p_size integer DEFAULT 10, p_query text DEFAULT NULL::text, p_actionable_type text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$

DECLARE
    v_config              jsonb;
    v_actionable_config   jsonb;
    v_content             jsonb;
BEGIN

    ------------------------------------------------------------------
    -- NORMALIZE INPUT
    ------------------------------------------------------------------
    p_page := GREATEST(
        COALESCE(p_page, 0),
        0
    );

    p_size := GREATEST(
        COALESCE(p_size, 10),
        1
    );

    p_query :=
        NULLIF(
            TRIM(p_query),
            ''
        );

    p_actionable_type :=
        NULLIF(
            TRIM(p_actionable_type),
            ''
        );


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
    -- Allowed:
    --   Open
    --   Pause
    --   In Progress
    --
    -- If the input request is not in one of these statuses,
    -- there are no possible assignments.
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
    SELECT
        aem.actionable_config
    INTO
        v_config
    FROM public.actionables_execution_metadata aem
    ORDER BY
        aem.in_record_id DESC
    LIMIT 1;


    ------------------------------------------------------------------
    -- METADATA MUST EXIST
    ------------------------------------------------------------------
    IF v_config IS NULL THEN

        RAISE EXCEPTION
            'Actionables execution metadata is not configured.'
            USING ERRCODE = '23514';

    END IF;


    ------------------------------------------------------------------
    -- GET ACTIONABLE CONFIGURATION
    --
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

        SELECT
            x.value
        INTO
            v_actionable_config
        FROM jsonb_each(
            COALESCE(
                v_config
                    -> 'Request'
                    -> 'Actionable',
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
    -- PROCESS ALL STEPS OF THE ACTIONABLE
    --
    -- Step number is no longer an input parameter.
    --
    -- Every configured step is evaluated and its Step Owner rule
    -- determines the possible candidate requests.
    ------------------------------------------------------------------
    WITH actionable_steps AS (

        SELECT
            s.key::integer AS step_number,

            s.value AS step_config,

            NULLIF(
                TRIM(
                    s.value ->> 'Step Type'
                ),
                ''
            ) AS step_type,

            NULLIF(
                TRIM(
                    s.value ->> 'Step Owner'
                ),
                ''
            ) AS step_owner_rule

        FROM jsonb_each(
            COALESCE(
                v_actionable_config -> 'Steps',
                '{}'::jsonb
            )
        ) s
WHERE s.key::integer <> 1
    ),


    ------------------------------------------------------------------
    -- REQUEST HIERARCHY
    --
    -- Resolve once and reuse for all configured steps.
    ------------------------------------------------------------------
    hierarchy AS (

        SELECT
            h.*
        FROM public.chat_groups_requests_hierarchy_all_modules_v4(
            p_request_id
        ) h
    ),


    ------------------------------------------------------------------
    -- BUILD CANDIDATE REQUESTS FOR ALL STEPS
    ------------------------------------------------------------------
    candidate_requests AS (

        ----------------------------------------------------------------
        -- REQUEST OWNER
        --
        -- Candidate = current/input request.
        ----------------------------------------------------------------
        SELECT
            ast.step_number,
            ast.step_type,
            ast.step_owner_rule,
            p_request_id AS candidate_request_id

        FROM actionable_steps ast

        WHERE LOWER(TRIM(ast.step_owner_rule))
              = 'request owner'


        UNION ALL


        ----------------------------------------------------------------
        -- ANY PARENT REQUEST
        --
        -- Candidate = every request in all_parents.
        ----------------------------------------------------------------
        SELECT
            ast.step_number,
            ast.step_type,
            ast.step_owner_rule,
            p.parent_request_id AS candidate_request_id

        FROM actionable_steps ast

        CROSS JOIN hierarchy h

        CROSS JOIN LATERAL unnest(
            COALESCE(
                h.all_parents,
                ARRAY[]::bigint[]
            )
        ) AS p(parent_request_id)

        WHERE LOWER(TRIM(ast.step_owner_rule))
              = 'any parent request'


        UNION ALL


        ----------------------------------------------------------------
        -- IMMEDIATE PARENT REQUEST OWNER
        ----------------------------------------------------------------
        SELECT
            ast.step_number,
            ast.step_type,
            ast.step_owner_rule,

            h.all_parents[
                cardinality(h.all_parents)
            ] AS candidate_request_id

        FROM actionable_steps ast

        CROSS JOIN hierarchy h

        WHERE LOWER(TRIM(ast.step_owner_rule))
              = 'immediate parent request owner'

          AND cardinality(h.all_parents) > 0


        UNION ALL


        ----------------------------------------------------------------
        -- IMMEDIATE CHILD REQUEST OWNER
        ----------------------------------------------------------------
        SELECT
            ast.step_number,
            ast.step_type,
            ast.step_owner_rule,

            c.child_request_id AS candidate_request_id

        FROM actionable_steps ast

        CROSS JOIN hierarchy h

        CROSS JOIN LATERAL unnest(
            COALESCE(
                h.immediate_children,
                ARRAY[]::bigint[]
            )
        ) AS c(child_request_id)

        WHERE LOWER(TRIM(ast.step_owner_rule))
              = 'immediate child request owner'
    ),


    ------------------------------------------------------------------
    -- GET CANDIDATE REQUEST + OWNER DATA
    ------------------------------------------------------------------
    candidate_data AS (

        SELECT DISTINCT

            cr.step_number,

            cr.step_type,

            cr.step_owner_rule,

            cr.candidate_request_id AS request_id,

            r.summary::text AS summary,

            u.in_record_id AS owner_id,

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
          -- CANDIDATE REQUEST STATUS
          ----------------------------------------------------------------
          AND LOWER(TRIM(r.status::text)) IN (
              'open',
              'pause',
              'in progress'
          )


          ----------------------------------------------------------------
          -- SEARCH
          --
          -- Query searches:
          --   1. Owner full name
          --   2. Request summary
          --   3. Request ID
          ----------------------------------------------------------------
          AND (
              p_query IS NULL

              OR LOWER(
                  COALESCE(
                      u.gen_full_name::text,
                      ''
                  )
              ) LIKE '%' || LOWER(p_query) || '%'

              OR LOWER(
                  COALESCE(
                      r.summary::text,
                      ''
                  )
              ) LIKE '%' || LOWER(p_query) || '%'

              OR r.in_record_id::text
                 LIKE '%' || p_query || '%'
          )
    ),


    ------------------------------------------------------------------
    -- ZERO-BASED PAGINATION
    ------------------------------------------------------------------
    numbered AS (

        SELECT
            cd.step_number,
            cd.step_type,
            cd.step_owner_rule,
            cd.request_id,
            cd.summary,
            cd.owner_id,
            cd.owner,

            ROW_NUMBER() OVER (
                ORDER BY
                    cd.step_number,
                    cd.owner,
                    cd.request_id
            ) AS rn

        FROM candidate_data cd
    )


    ------------------------------------------------------------------
    -- RETURN ONLY REQUIRED JSON FIELDS
    --
    -- Excluded:
    --   stepType
    --   stepOwner
    --   stepNumber
    --
    -- Included:
    --   requestId
    --   summary
    --   ownerId
    --   owner
    ------------------------------------------------------------------
    SELECT
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'requestId',
                    n.request_id,

                    'summary',
                    n.summary,

                    'ownerId',
                    n.owner_id,

                    'owner',
                    n.owner
                )
                ORDER BY
                    n.step_number,
                    n.owner,
                    n.request_id
            ),
            '[]'::jsonb
        )
    INTO
        v_content

    FROM numbered n

    WHERE n.rn > (
        p_page * p_size
    )

    AND n.rn <= (
        (p_page + 1) * p_size
    );


    ------------------------------------------------------------------
    -- FINAL RESPONSE
    ------------------------------------------------------------------
    RETURN v_content;

END;
$function$
;
