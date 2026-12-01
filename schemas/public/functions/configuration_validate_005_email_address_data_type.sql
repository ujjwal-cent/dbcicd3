-- DROP FUNCTION public.configuration_validate_005_email_address_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_005_email_address_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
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

    v_default_email         text;
    v_default_domain        text;

    v_domain_name           text;

BEGIN

    -------------------------------------------------------------------------
    -- 1. Validate validation_config itself
    -------------------------------------------------------------------------

    IF p_validation_config IS NULL THEN
        RAISE EXCEPTION
            'validation_config is required for Email Address %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    IF jsonb_typeof(p_validation_config) <> 'object' THEN
        RAISE EXCEPTION
            'validation_config for Email Address %.%.% must be a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 2. Validate supported configuration keys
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
            'Supported keys are: min_length, max_length, domain_type, '
            'allowed_domains. Received: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 3. Validate min_length
    -------------------------------------------------------------------------

    IF p_validation_config ? 'min_length' THEN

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

        IF (p_validation_config ->> 'min_length') !~ '^-?[0-9]+$' THEN
            RAISE EXCEPTION
                'min_length for Email Address %.%.% must be an integer.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;

        v_min_length :=
            (p_validation_config ->> 'min_length')::integer;

    END IF;


    -------------------------------------------------------------------------
    -- 4. Validate max_length
    -------------------------------------------------------------------------

    IF p_validation_config ? 'max_length' THEN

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

        IF (p_validation_config ->> 'max_length') !~ '^-?[0-9]+$' THEN
            RAISE EXCEPTION
                'max_length for Email Address %.%.% must be an integer.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;

        v_max_length :=
            (p_validation_config ->> 'max_length')::integer;

    END IF;


    -------------------------------------------------------------------------
    -- 5. Validate min_length >= 0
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
    -- 6. Validate max_length >= 0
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
    -- 7. Validate min_length <= max_length
    -------------------------------------------------------------------------

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
       AND v_min_length > v_max_length
    THEN
        RAISE EXCEPTION
            'Invalid validation configuration for Email Address %.%.%. '
            'min_length (%) cannot be greater than max_length (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min_length,
            v_max_length
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 8. Validate domain_type
    --
    -- If omitted, default to Any Domain.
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
    -- 9. Read allowed_domains
    -------------------------------------------------------------------------

    v_allowed_domains :=
        p_validation_config -> 'allowed_domains';


    -------------------------------------------------------------------------
    -- 10. allowed_domains rules
    --
    -- Specific Domains:
    --     required, array, non-empty.
    --
    -- Any Domain / Business Email Only:
    --     allowed_domains is not required.
    -------------------------------------------------------------------------

    IF v_domain_type = 'Specific Domains'
    THEN

        IF v_allowed_domains IS NULL THEN
            RAISE EXCEPTION
                '"allowed_domains" is required when domain_type is '
                '"Specific Domains" for Email Address %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        IF jsonb_typeof(v_allowed_domains) <> 'array'
        THEN
            RAISE EXCEPTION
                '"allowed_domains" for Email Address %.%.% '
                'must be a JSON array.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        IF jsonb_array_length(v_allowed_domains) = 0
        THEN
            RAISE EXCEPTION
                '"allowed_domains" for Email Address %.%.% '
                'cannot be empty when domain_type is "Specific Domains".',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Every item must be a string.
        ---------------------------------------------------------------------

        IF EXISTS (
            SELECT 1
            FROM jsonb_array_elements(v_allowed_domains) AS d(value)
            WHERE jsonb_typeof(d.value) <> 'string'
        )
        THEN
            RAISE EXCEPTION
                '"allowed_domains" for Email Address %.%.% '
                'must contain only strings.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- No blank domains.
        ---------------------------------------------------------------------

        IF EXISTS (
            SELECT 1
            FROM jsonb_array_elements_text(v_allowed_domains)
                AS d(domain_name)
            WHERE btrim(d.domain_name) = ''
        )
        THEN
            RAISE EXCEPTION
                '"allowed_domains" for Email Address %.%.% '
                'cannot contain empty or whitespace-only domains.',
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
                'Invalid domain in "allowed_domains" for Email Address %.%.%. '
                'Expected values such as example.com or company.org.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Reject duplicates case-insensitively.
        ---------------------------------------------------------------------

        IF (
            SELECT count(*)
            FROM jsonb_array_elements_text(v_allowed_domains)
        )
        <>
        (
            SELECT count(
                DISTINCT lower(btrim(d.domain_name))
            )
            FROM jsonb_array_elements_text(v_allowed_domains)
                AS d(domain_name)
        )
        THEN
            RAISE EXCEPTION
                '"allowed_domains" for Email Address %.%.% '
                'contains duplicate domains.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;

    END IF;


    -------------------------------------------------------------------------
    -- 11. Validate default_value
    --
    -- default_value is optional.
    -- If supplied, it must be a complete email address.
    -------------------------------------------------------------------------

    IF p_default_value IS NOT NULL
       AND btrim(p_default_value) <> ''
    THEN

        ---------------------------------------------------------------------
        -- Reject leading/trailing whitespace.
        ---------------------------------------------------------------------

        IF p_default_value <> btrim(p_default_value)
        THEN
            RAISE EXCEPTION
                'Invalid default_value "%" for Email Address %.%.%. '
                'Default email must not contain leading or trailing whitespace.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        v_default_email :=
            p_default_value;


        ---------------------------------------------------------------------
        -- Length validation
        ---------------------------------------------------------------------

        IF v_min_length IS NOT NULL
           AND char_length(v_default_email) < v_min_length
        THEN
            RAISE EXCEPTION
                'Invalid default_value "%" for Email Address %.%.%. '
                'Length % is less than min_length %.',
                v_default_email,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                char_length(v_default_email),
                v_min_length
            USING ERRCODE = '22023';
        END IF;


        IF v_max_length IS NOT NULL
           AND char_length(v_default_email) > v_max_length
        THEN
            RAISE EXCEPTION
                'Invalid default_value "%" for Email Address %.%.%. '
                'Length % exceeds max_length %.',
                v_default_email,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                char_length(v_default_email),
                v_max_length
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Basic email syntax
        ---------------------------------------------------------------------

        IF v_default_email !~*
            '^[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}$'
        THEN
            RAISE EXCEPTION
                'Invalid default_value "%" for Email Address %.%.%. '
                'Expected a valid email address.',
                v_default_email,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Extract domain
        ---------------------------------------------------------------------

        v_default_domain :=
            lower(
                btrim(
                    split_part(
                        v_default_email,
                        '@',
                        2
                    )
                )
            );


        ---------------------------------------------------------------------
        -- Business Email Only
        ---------------------------------------------------------------------

        IF v_domain_type = 'Business Email Only'
        THEN

            IF v_default_domain IN (
                'gmail.com',
                'googlemail.com',
                'yahoo.com',
                'yahoo.co.in',
                'hotmail.com',
                'outlook.com',
                'live.com',
                'msn.com',
                'icloud.com',
                'me.com',
                'mac.com',
                'aol.com',
                'proton.me',
                'protonmail.com',
                'gmx.com',
                'mail.com',
                'yandex.com',
                'rediffmail.com'
            )
            THEN
                RAISE EXCEPTION
                    'Invalid default_value "%" for Email Address %.%.%. '
                    'Domain "%" is not allowed for Business Email Only.',
                    v_default_email,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_default_domain
                USING ERRCODE = '22023';
            END IF;

        END IF;


        ---------------------------------------------------------------------
        -- Specific Domains
        ---------------------------------------------------------------------

        IF v_domain_type = 'Specific Domains'
        THEN

            IF NOT EXISTS (
                SELECT 1
                FROM jsonb_array_elements_text(v_allowed_domains)
                    AS d(domain_name)
                WHERE lower(btrim(d.domain_name))
                    = v_default_domain
            )
            THEN
                RAISE EXCEPTION
                    'Invalid default_value "%" for Email Address %.%.%. '
                    'Domain "%" is not included in allowed_domains: %.',
                    v_default_email,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_default_domain,
                    v_allowed_domains
                USING ERRCODE = '22023';
            END IF;

        END IF;

    END IF;


    -------------------------------------------------------------------------
    -- 12. Resolve physical table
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
    -- 13. Resolve physical column
    -------------------------------------------------------------------------

    SELECT a.atttypid
    INTO STRICT v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    -------------------------------------------------------------------------
    -- 14. Validate physical datatype
    -------------------------------------------------------------------------

    SELECT pg_catalog.format_type(
        v_column_type_oid,
        NULL
    )
    INTO v_actual_data_type;


    IF v_column_type_oid <> 'public.email_address'::regtype::oid
    THEN
        RAISE EXCEPTION
            'Invalid physical datatype for Email Address %.%.%. '
            'Expected public.email_address, found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
        USING ERRCODE = '42804';
    END IF;


    RETURN;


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
            'Multiple physical tables or columns found while validating '
            'Email Address. Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;
$function$
;
