-- DROP FUNCTION public.configuration_validate_018_timefield_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_018_timefield_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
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
    v_default_time              time with time zone;

    v_invalid_keys              text[];

    v_allowed_keys              text[] := ARRAY[
        'earliest_allowed_time',
        'latest_allowed_time',
        'allowed_time_format'
    ];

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
     * 10. Get actual physical datatype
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
     * This handles:
     *
     *     public.timefield
     *         ↓
     *     time with time zone / timetz
     *
     * ================================================================
     */

    SELECT pg_catalog.format_type(
        CASE
            WHEN t.typtype = 'd'
                THEN t.typbasetype
            ELSE t.oid
        END,
        CASE
            WHEN t.typtype = 'd'
                THEN t.typtypmod
            ELSE -1
        END
    )
    INTO v_base_data_type
    FROM pg_catalog.pg_type AS t
    WHERE t.oid = v_column_type_oid;


    /*
     * ================================================================
     * 12. Validate underlying datatype
     *
     * Accept:
     *
     *     time with time zone
     *     timetz
     *
     * This allows the custom public.timefield domain/type.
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
     * 13. Validate default_value
     * ================================================================
     */

    IF p_default_value IS NOT NULL
       AND btrim(p_default_value) <> ''
    THEN

        BEGIN

            v_default_time :=
                btrim(p_default_value)::time with time zone;

        EXCEPTION
            WHEN invalid_text_representation
              OR datetime_field_overflow
            THEN

                RAISE EXCEPTION
                    'Invalid default_value "%" for timefield %.%.%. '
                    'Expected a valid time with time zone, '
                    'for example "09:30:00+05:30".',
                    p_default_value,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                USING ERRCODE = '22007';

        END;


        /*
         * ============================================================
         * 14. Validate default against earliest_allowed_time
         * ============================================================
         */

        IF v_earliest_allowed_time IS NOT NULL
           AND v_default_time < v_earliest_allowed_time
        THEN
            RAISE EXCEPTION
                'Default time % is earlier than '
                'earliest_allowed_time %.',
                v_default_time,
                v_earliest_allowed_time
            USING ERRCODE = '22023';
        END IF;


        /*
         * ============================================================
         * 15. Validate default against latest_allowed_time
         * ============================================================
         */

        IF v_latest_allowed_time IS NOT NULL
           AND v_default_time > v_latest_allowed_time
        THEN
            RAISE EXCEPTION
                'Default time % is later than '
                'latest_allowed_time %.',
                v_default_time,
                v_latest_allowed_time
            USING ERRCODE = '22023';
        END IF;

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
