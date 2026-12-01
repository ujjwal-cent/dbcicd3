-- DROP FUNCTION public.constraints_018_data_type_timefield(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_018_data_type_timefield(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_relation_oid              oid;
    v_column_type_oid           oid;

    v_actual_data_type          text;
    v_base_data_type            text;

    v_earliest_text             text;
    v_latest_text               text;
    v_allowed_time_format       text;

    v_earliest_allowed_time     time with time zone;
    v_latest_allowed_time       time with time zone;

    v_invalid_keys              text[];

    v_allowed_keys              text[] := ARRAY[
        'earliest_allowed_time',
        'latest_allowed_time',
        'allowed_time_format'
    ];

    v_constraint_name           text;
    v_constraint_definition     text;

BEGIN

    /*
     * ================================================================
     * 1. Validate validation_config
     * ================================================================
     */

    IF p_validation_config IS NULL
    THEN
        RAISE EXCEPTION
            'Timefield validation_config cannot be NULL.'
        USING ERRCODE = '22023';
    END IF;


    IF jsonb_typeof(p_validation_config) <> 'object'
    THEN
        RAISE EXCEPTION
            'Timefield validation_config must be a JSON object.'
        USING ERRCODE = '22023';
    END IF;


    /*
     * ================================================================
     * 2. Reject unsupported configuration keys
     * ================================================================
     */

    SELECT array_agg(key ORDER BY key)
    INTO v_invalid_keys
    FROM jsonb_object_keys(p_validation_config) AS key
    WHERE NOT (key = ANY (v_allowed_keys));

    IF v_invalid_keys IS NOT NULL
    THEN
        RAISE EXCEPTION
            'Unsupported timefield validation_config key(s): %.',
            array_to_string(v_invalid_keys, ', ')
        USING ERRCODE = '22023';
    END IF;


    /*
     * ================================================================
     * 3. Read configuration
     * ================================================================
     */

    v_earliest_text :=
        NULLIF(
            btrim(
                p_validation_config->>'earliest_allowed_time'
            ),
            ''
        );

    v_latest_text :=
        NULLIF(
            btrim(
                p_validation_config->>'latest_allowed_time'
            ),
            ''
        );

    v_allowed_time_format :=
        NULLIF(
            btrim(
                p_validation_config->>'allowed_time_format'
            ),
            ''
        );


    /*
     * ================================================================
     * 4. Validate allowed_time_format
     *
     * This is metadata/input-format validation.
     * It is not embedded into the physical CHECK constraint.
     * ================================================================
     */

    IF v_allowed_time_format IS NULL
    THEN
        RAISE EXCEPTION
            'Timefield "allowed_time_format" is required. '
            'Allowed values are "24 hr" or "12 hr".'
        USING ERRCODE = '22023';
    END IF;


    IF lower(v_allowed_time_format) NOT IN (
        '24 hr',
        '12 hr'
    )
    THEN
        RAISE EXCEPTION
            'Invalid timefield allowed_time_format "%". '
            'Allowed values are "24 hr" or "12 hr".',
            v_allowed_time_format
        USING ERRCODE = '22023';
    END IF;


    /*
     * ================================================================
     * 5. Validate earliest_allowed_time
     * ================================================================
     */

    IF v_earliest_text IS NOT NULL
    THEN

        BEGIN

            v_earliest_allowed_time :=
                v_earliest_text::time with time zone;

        EXCEPTION
            WHEN invalid_text_representation
              OR datetime_field_overflow
            THEN

                RAISE EXCEPTION
                    'Invalid earliest_allowed_time "%". '
                    'Expected a valid time with time zone, '
                    'for example "09:00:00+05:30".',
                    v_earliest_text
                USING ERRCODE = '22007';

        END;

    END IF;


    /*
     * ================================================================
     * 6. Validate latest_allowed_time
     * ================================================================
     */

    IF v_latest_text IS NOT NULL
    THEN

        BEGIN

            v_latest_allowed_time :=
                v_latest_text::time with time zone;

        EXCEPTION
            WHEN invalid_text_representation
              OR datetime_field_overflow
            THEN

                RAISE EXCEPTION
                    'Invalid latest_allowed_time "%". '
                    'Expected a valid time with time zone, '
                    'for example "18:00:00+05:30".',
                    v_latest_text
                USING ERRCODE = '22007';

        END;

    END IF;


    /*
     * ================================================================
     * 7. Validate time range
     * ================================================================
     */

    IF v_earliest_allowed_time IS NOT NULL
       AND v_latest_allowed_time IS NOT NULL
       AND v_earliest_allowed_time > v_latest_allowed_time
    THEN
        RAISE EXCEPTION
            'earliest_allowed_time (%) cannot be later than '
            'latest_allowed_time (%).',
            v_earliest_allowed_time,
            v_latest_allowed_time
        USING ERRCODE = '22023';
    END IF;


    /*
     * ================================================================
     * 8. Resolve physical table
     * ================================================================
     */

    SELECT c.oid
    INTO STRICT v_relation_oid
    FROM pg_catalog.pg_class AS c
    JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');


    /*
     * ================================================================
     * 9. Resolve physical column
     * ================================================================
     */

    SELECT a.atttypid
    INTO STRICT v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    /*
     * ================================================================
     * 10. Get declared physical datatype
     *
     * Example:
     *
     *     public.timefield
     *
     * ================================================================
     */

    SELECT pg_catalog.format_type(
        a.atttypid,
        a.atttypmod
    )
    INTO v_actual_data_type
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    /*
     * ================================================================
     * 11. Resolve underlying/base datatype
     *
     * Supports custom domains such as:
     *
     *     public.timefield
     *             ↓
     *     time with time zone
     *
     * ================================================================
     */

    SELECT
        CASE
            WHEN t.typtype = 'd'
            THEN pg_catalog.format_type(
                t.typbasetype,
                t.typtypmod
            )
            ELSE pg_catalog.format_type(
                t.oid,
                -1
            )
        END
    INTO v_base_data_type
    FROM pg_catalog.pg_type AS t
    WHERE t.oid = v_column_type_oid;


    /*
     * ================================================================
     * 12. Validate underlying datatype
     * ================================================================
     */

    IF v_base_data_type NOT IN (
        'time with time zone',
        'timetz'
    )
    THEN
        RAISE EXCEPTION
            'Invalid physical datatype for %.%.%. '
            'Expected underlying datatype "time with time zone", '
            'found physical type "%" with underlying type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type,
            v_base_data_type
        USING ERRCODE = '42804';
    END IF;


    /*
     * ================================================================
     * 13. Generate deterministic constraint name
     * ================================================================
     */

    v_constraint_name :=
        format(
            'chk_%s_%s_timefield_validation',
            lower(
                regexp_replace(
                    p_table_api_name,
                    '[^a-zA-Z0-9]+',
                    '_',
                    'g'
                )
            ),
            lower(
                regexp_replace(
                    p_node_api_name,
                    '[^a-zA-Z0-9]+',
                    '_',
                    'g'
                )
            )
        );

    /*
     * PostgreSQL identifier maximum = 63 characters.
     */

    v_constraint_name :=
        left(v_constraint_name, 63);


    /*
     * ================================================================
     * 14. Build physical CHECK constraint
     *
     * NULL values remain allowed.
     *
     * allowed_time_format is intentionally NOT enforced here because
     * PostgreSQL stores the semantic time value, not the user's
     * 12-hour/24-hour textual representation.
     * ================================================================
     */

    IF v_earliest_allowed_time IS NOT NULL
       AND v_latest_allowed_time IS NOT NULL
    THEN

        v_constraint_definition :=
            format(
                'CHECK (
                    %1$I IS NULL
                    OR (
                        %1$I >= %2$L::time with time zone
                        AND %1$I <= %3$L::time with time zone
                    )
                )',
                p_node_api_name,
                v_earliest_allowed_time,
                v_latest_allowed_time
            );

    ELSIF v_earliest_allowed_time IS NOT NULL
    THEN

        v_constraint_definition :=
            format(
                'CHECK (
                    %1$I IS NULL
                    OR %1$I >= %2$L::time with time zone
                )',
                p_node_api_name,
                v_earliest_allowed_time
            );

    ELSIF v_latest_allowed_time IS NOT NULL
    THEN

        v_constraint_definition :=
            format(
                'CHECK (
                    %1$I IS NULL
                    OR %1$I <= %2$L::time with time zone
                )',
                p_node_api_name,
                v_latest_allowed_time
            );

    ELSE

        /*
         * No physical time boundary configured.
         * Do not create an unnecessary CHECK.
         */

        v_constraint_definition := NULL;

    END IF;


    /*
     * ================================================================
     * 15. Serialize concurrent DDL
     * ================================================================
     */

    PERFORM pg_catalog.pg_advisory_xact_lock(
        hashtextextended(
            format(
                '%I.%I.%I',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            ),
            0
        )
    );


    /*
     * ================================================================
     * 16. Remove previous generated constraint
     * ================================================================
     */

    EXECUTE format(
        'ALTER TABLE %I.%I
         DROP CONSTRAINT IF EXISTS %I',
        p_schema_name,
        p_table_api_name,
        v_constraint_name
    );


    /*
     * ================================================================
     * 17. Create new generated constraint
     * ================================================================
     */

    IF v_constraint_definition IS NOT NULL
    THEN

        EXECUTE format(
            'ALTER TABLE %I.%I
             ADD CONSTRAINT %I %s',
            p_schema_name,
            p_table_api_name,
            v_constraint_name,
            v_constraint_definition
        );

    END IF;


    RETURN;


EXCEPTION

    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Physical table or column not found for %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '42704';

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple physical objects found while resolving %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;
$function$
;
