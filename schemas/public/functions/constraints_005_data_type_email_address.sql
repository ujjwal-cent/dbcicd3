-- DROP FUNCTION public.constraints_005_data_type_email_address(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_005_data_type_email_address(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    v_relation_oid          oid;
    v_column_type_oid       oid;
    v_actual_data_type      text;

    v_min_length            integer;
    v_max_length            integer;

    v_domain_type           text;
    v_allowed_domains       jsonb;
    v_domain_expression     text;

    v_constraint_name       text;
    v_check_expression      text;

BEGIN

    -------------------------------------------------------------------------
    -- 1. Resolve physical table
    -------------------------------------------------------------------------

    SELECT c.oid
    INTO STRICT v_relation_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');


    -------------------------------------------------------------------------
    -- 2. Resolve physical column
    -------------------------------------------------------------------------

    SELECT a.atttypid
    INTO STRICT v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    -------------------------------------------------------------------------
    -- 3. Validate physical datatype
    --
    -- Email Address should be text-compatible.
    -------------------------------------------------------------------------

    SELECT pg_catalog.format_type(
        v_column_type_oid,
        NULL
    )
    INTO v_actual_data_type;


    IF NOT (
        v_column_type_oid = 'text'::regtype::oid
        OR v_column_type_oid = 'varchar'::regtype::oid
        OR v_column_type_oid = 'character varying'::regtype::oid
        OR v_column_type_oid = 'public.email_address'::regtype::oid
    )
    THEN
        RAISE EXCEPTION
            'Invalid physical datatype for Email Address %.%.%. '
            'Expected text-compatible type or public.email_address, found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
        USING ERRCODE = '42804';
    END IF;


    -------------------------------------------------------------------------
    -- 4. Generated constraint name
    -------------------------------------------------------------------------

    v_constraint_name :=
        format(
            'chk_%s_%s_email_address_validation',
            p_table_api_name,
            p_node_api_name
        );


    -------------------------------------------------------------------------
    -- 5. Remove existing generated constraint
    -------------------------------------------------------------------------

    EXECUTE format(
        'ALTER TABLE %I.%I
         DROP CONSTRAINT IF EXISTS %I',
        p_schema_name,
        p_table_api_name,
        v_constraint_name
    );


    -------------------------------------------------------------------------
    -- 6. No validation configuration
    -------------------------------------------------------------------------

    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
    THEN
        RETURN;
    END IF;


    -------------------------------------------------------------------------
    -- 7. validation_config must be an object
    -------------------------------------------------------------------------

    IF jsonb_typeof(p_validation_config) <> 'object'
    THEN
        RAISE EXCEPTION
            'validation_config for Email Address %.%.% '
            'must be a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 8. Validate supported keys
    --
    -- Supported:
    --
    -- min_length
    -- max_length
    -- domain_type
    -- allowed_domains
    -------------------------------------------------------------------------

    IF EXISTS (
        SELECT 1
        FROM jsonb_object_keys(p_validation_config) AS k(key_name)
        WHERE k.key_name NOT IN (
            'min_length',
            'max_length',
            'domain_type',
            'allowed_domains'
        )
    )
    THEN
        RAISE EXCEPTION
            'Unsupported key in Email Address validation_config for %.%.%. '
            'Supported keys: min_length, max_length, domain_type, '
            'allowed_domains. Configuration: %',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 9. Parse min_length
    -------------------------------------------------------------------------

    IF p_validation_config ? 'min_length'
    THEN

        IF jsonb_typeof(
            p_validation_config -> 'min_length'
        ) <> 'number'
        THEN
            RAISE EXCEPTION
                'min_length for Email Address %.%.% must be a number.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;

        v_min_length :=
            (p_validation_config ->> 'min_length')::integer;

    END IF;


    -------------------------------------------------------------------------
    -- 10. Parse max_length
    -------------------------------------------------------------------------

    IF p_validation_config ? 'max_length'
    THEN

        IF jsonb_typeof(
            p_validation_config -> 'max_length'
        ) <> 'number'
        THEN
            RAISE EXCEPTION
                'max_length for Email Address %.%.% must be a number.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;

        v_max_length :=
            (p_validation_config ->> 'max_length')::integer;

    END IF;


    -------------------------------------------------------------------------
    -- 11. Validate min_length
    -------------------------------------------------------------------------

    IF v_min_length IS NOT NULL
       AND v_min_length < 0
    THEN
        RAISE EXCEPTION
            'Invalid min_length % for Email Address %.%.%. '
            'min_length cannot be negative.',
            v_min_length,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 12. Validate max_length
    -------------------------------------------------------------------------

    IF v_max_length IS NOT NULL
       AND v_max_length < 0
    THEN
        RAISE EXCEPTION
            'Invalid max_length % for Email Address %.%.%. '
            'max_length cannot be negative.',
            v_max_length,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 13. Validate min <= max
    -------------------------------------------------------------------------

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
       AND v_min_length > v_max_length
    THEN
        RAISE EXCEPTION
            'Invalid validation_config for Email Address %.%.%. '
            'min_length (%) cannot be greater than max_length (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min_length,
            v_max_length
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 14. Resolve domain_type
    -------------------------------------------------------------------------

    v_domain_type :=
        COALESCE(
            NULLIF(
                btrim(
                    p_validation_config ->> 'domain_type'
                ),
                ''
            ),
            'Any Domain'
        );


    -------------------------------------------------------------------------
    -- 15. Validate domain_type
    -------------------------------------------------------------------------

    IF v_domain_type NOT IN (
        'Any Domain',
        'Business Email Only',
        'Specific Domains'
    )
    THEN
        RAISE EXCEPTION
            'Invalid email domain configuration "%" for Email Address %.%.%. '
            'Expected: Any Domain, Business Email Only, or Specific Domains.',
            v_domain_type,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 16. Read allowed_domains
    -------------------------------------------------------------------------

    v_allowed_domains :=
        p_validation_config -> 'allowed_domains';


    -------------------------------------------------------------------------
    -- 17. Specific Domains validation
    -------------------------------------------------------------------------

    IF v_domain_type = 'Specific Domains'
    THEN

        IF v_allowed_domains IS NULL
           OR jsonb_typeof(v_allowed_domains) <> 'array'
           OR jsonb_array_length(v_allowed_domains) = 0
        THEN
            RAISE EXCEPTION
                'Specific Domains configured for Email Address %.%.%, '
                'but no allowed_domains were provided.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Every value must be a non-empty string.
        ---------------------------------------------------------------------

        IF EXISTS (
            SELECT 1
            FROM jsonb_array_elements(v_allowed_domains) AS d(value)
            WHERE jsonb_typeof(d.value) <> 'string'
               OR btrim(d.value #>> '{}') = ''
        )
        THEN
            RAISE EXCEPTION
                'allowed_domains for Email Address %.%.% '
                'must contain only non-empty strings.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Validate domain format.
        --
        -- Examples:
        -- example.com
        -- company.org
        -- example.co.in
        ---------------------------------------------------------------------

        IF EXISTS (
            SELECT 1
            FROM jsonb_array_elements_text(v_allowed_domains)
                AS d(domain_name)
            WHERE lower(btrim(d.domain_name))
                  !~ '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$'
        )
        THEN
            RAISE EXCEPTION
                'One or more invalid domains were provided for Email Address %.%.%. '
                'Expected domains such as example.com or company.org.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Reject duplicate domains, case-insensitively.
        ---------------------------------------------------------------------

        IF (
            SELECT count(*)
            FROM jsonb_array_elements_text(v_allowed_domains)
        )
        <>
        (
            SELECT count(DISTINCT lower(btrim(d.domain_name)))
            FROM jsonb_array_elements_text(v_allowed_domains)
                AS d(domain_name)
        )
        THEN
            RAISE EXCEPTION
                'allowed_domains for Email Address %.%.% '
                'contains duplicate domains.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;

    END IF;


    -------------------------------------------------------------------------
    -- 18. Build CHECK expression
    -------------------------------------------------------------------------

    v_check_expression := NULL;


    -------------------------------------------------------------------------
    -- 19. Minimum length
    -------------------------------------------------------------------------

    IF v_min_length IS NOT NULL
    THEN

        v_check_expression :=
            format(
                'char_length(%I) >= %s',
                p_node_api_name,
                v_min_length
            );

    END IF;


    -------------------------------------------------------------------------
    -- 20. Maximum length
    -------------------------------------------------------------------------

    IF v_max_length IS NOT NULL
    THEN

        IF v_check_expression IS NOT NULL
        THEN
            v_check_expression :=
                v_check_expression || ' AND ';
        END IF;

        v_check_expression :=
            v_check_expression ||
            format(
                'char_length(%I) <= %s',
                p_node_api_name,
                v_max_length
            );

    END IF;


    -------------------------------------------------------------------------
    -- 21. Basic email format
    -------------------------------------------------------------------------

    IF v_check_expression IS NOT NULL
    THEN
        v_check_expression :=
            v_check_expression || ' AND ';
    END IF;

    v_check_expression :=
        v_check_expression ||
        format(
            '%I ~* %L',
            p_node_api_name,
            '^[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}$'
        );


    -------------------------------------------------------------------------
    -- 22. Business Email Only
    -------------------------------------------------------------------------

    IF v_domain_type = 'Business Email Only'
    THEN

        v_check_expression :=
            v_check_expression || ' AND ';

        v_check_expression :=
            v_check_expression ||
            format(
                'lower(split_part(btrim(%I), ''@'', 2)) NOT IN (%s)',
                p_node_api_name,
                quote_literal('gmail.com') || ', ' ||
                quote_literal('googlemail.com') || ', ' ||
                quote_literal('yahoo.com') || ', ' ||
                quote_literal('yahoo.co.in') || ', ' ||
                quote_literal('hotmail.com') || ', ' ||
                quote_literal('outlook.com') || ', ' ||
                quote_literal('live.com') || ', ' ||
                quote_literal('msn.com') || ', ' ||
                quote_literal('icloud.com') || ', ' ||
                quote_literal('me.com') || ', ' ||
                quote_literal('mac.com') || ', ' ||
                quote_literal('aol.com') || ', ' ||
                quote_literal('proton.me') || ', ' ||
                quote_literal('protonmail.com') || ', ' ||
                quote_literal('gmx.com') || ', ' ||
                quote_literal('mail.com') || ', ' ||
                quote_literal('yandex.com') || ', ' ||
                quote_literal('rediffmail.com')
            );

    END IF;


    -------------------------------------------------------------------------
    -- 23. Specific Domains
    -------------------------------------------------------------------------

    IF v_domain_type = 'Specific Domains'
    THEN

        SELECT string_agg(
                   quote_literal(
                       lower(btrim(d.domain_name))
                   ),
                   ', '
                   ORDER BY lower(btrim(d.domain_name))
               )
        INTO v_domain_expression
        FROM jsonb_array_elements_text(v_allowed_domains)
            AS d(domain_name);


        v_check_expression :=
            v_check_expression || ' AND ';


        v_check_expression :=
            v_check_expression ||
            format(
                'lower(split_part(btrim(%I), ''@'', 2)) IN (%s)',
                p_node_api_name,
                v_domain_expression
            );

    END IF;


    -------------------------------------------------------------------------
    -- 24. Serialize concurrent constraint changes
    -------------------------------------------------------------------------

    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtext(
            format(
                '%I.%I.%I.email_address_constraint',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            )
        )
    );


    -------------------------------------------------------------------------
    -- 25. Create physical CHECK constraint
    -------------------------------------------------------------------------

    EXECUTE format(
        'ALTER TABLE %I.%I
         ADD CONSTRAINT %I
         CHECK (%s)',
        p_schema_name,
        p_table_api_name,
        v_constraint_name,
        v_check_expression
    );


EXCEPTION

    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Email Address physical table or column not found. '
            'Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '42704';

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple physical tables or columns found while processing '
            'Email Address. Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;
$function$
;
