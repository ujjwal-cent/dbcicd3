-- DROP FUNCTION public.configuration_validate_019_one_one_lookup_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_019_one_one_lookup_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_relation_oid                  oid;
    v_column_type_oid               oid;
    v_column_base_type_oid          oid;

    v_actual_data_type              text;
    v_base_data_type               text;

    v_default_record_id             bigint;

    v_current_master_table_id      bigint;
    v_current_node_id              bigint;
    v_connected_table_id           bigint;
    v_inverse_node_id              bigint;

    v_inverse_node_api              text;
    v_inverse_node_table_id         bigint;

    v_resolved_ref_node_id          bigint;
    v_resolved_ref_node_api         text;
    v_resolved_ref_table_id         bigint;

    v_resolved_ref_schema           text;
    v_resolved_ref_table_api        text;

    v_ref_relation_oid              oid;
    v_ref_column_type_oid           oid;
    v_ref_column_base_type_oid      oid;

    v_ref_actual_data_type          text;
    v_ref_base_data_type             text;

    v_invalid_keys                 text[];
    v_allowed_keys                 text[] := ARRAY[]::text[];

    v_count                        bigint;

BEGIN

    /*
     * ================================================================
     * 1. Validate validation_config
     * ================================================================
     *
     * One-One Lookup currently has no datatype-specific
     * configuration keys.
     *
     * NULL and {} are allowed.
     *
     * Any supplied key is rejected.
     * ================================================================
     */

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) <> 'object'
    THEN
        RAISE EXCEPTION
            'One-One Lookup validation_config must be a JSON object.'
        USING ERRCODE = '22023';
    END IF;


    IF p_validation_config IS NOT NULL
       AND p_validation_config <> '{}'::jsonb
    THEN

        SELECT array_agg(key ORDER BY key)
        INTO v_invalid_keys
        FROM jsonb_object_keys(p_validation_config) AS key
        WHERE NOT (key = ANY(v_allowed_keys));

        IF v_invalid_keys IS NOT NULL
        THEN
            RAISE EXCEPTION
                'Unsupported One-One Lookup validation_config key(s): %. ',
                array_to_string(v_invalid_keys, ', ')
            USING ERRCODE = '22023';
        END IF;

    END IF;


    /*
     * ================================================================
     * 2. Validate node naming convention
     * ================================================================
     *
     * One-One Lookup nodes must be:
     *
     *     ref_%
     *
     * or
     *
     *     inv_%
     * ================================================================
     */

    IF p_node_api_name IS NULL
       OR (
            p_node_api_name NOT LIKE 'ref\_%' ESCAPE '\'
            AND
            p_node_api_name NOT LIKE 'inv\_%' ESCAPE '\'
          )
    THEN
        RAISE EXCEPTION
            'Invalid One-One Lookup node_api_name "%". '
            'Expected node_api_name beginning with "ref_" or "inv_".',
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    /*
     * ================================================================
     * 3. Resolve current master_table
     * ================================================================
     */

    SELECT count(*)
    INTO v_count
    FROM public.master_table AS mt
    WHERE mt.schema::text = p_schema_name
      AND mt.table_api_name::text = p_table_api_name;

    IF v_count = 0
    THEN
        RAISE EXCEPTION
            'Master table %.% does not exist.',
            p_schema_name,
            p_table_api_name
        USING ERRCODE = '42704';
    END IF;

    IF v_count > 1
    THEN
        RAISE EXCEPTION
            'Multiple master_table records found for %.%.',
            p_schema_name,
            p_table_api_name
        USING ERRCODE = '21000';
    END IF;

    SELECT mt.in_record_id
    INTO v_current_master_table_id
    FROM public.master_table AS mt
    WHERE mt.schema::text = p_schema_name
      AND mt.table_api_name::text = p_table_api_name;


    /*
     * ================================================================
     * 4. Resolve current master_node
     * ================================================================
     *
     * IMPORTANT:
     *
     * The current node may be either:
     *
     *     ref_%  -> physical node
     *     inv_%  -> metadata-only inverse node
     *
     * Therefore physical-column validation MUST NOT happen here.
     * ================================================================
     */

    SELECT count(*)
    INTO v_count
    FROM public.master_node AS mn
    WHERE mn.ref_master_table_in_record_id = v_current_master_table_id
      AND mn.node_api_name::text = p_node_api_name;

    IF v_count = 0
    THEN
        RAISE EXCEPTION
            'One-One Lookup master_node "%" does not exist for %.%.',
            p_node_api_name,
            p_schema_name,
            p_table_api_name
        USING ERRCODE = '42704';
    END IF;

    IF v_count > 1
    THEN
        RAISE EXCEPTION
            'Multiple master_node records found for %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';
    END IF;

    SELECT
        mn.in_record_id,
        mn.ref_master_table_in_record_id_connected,
        mn.ref_master_node_inverse_in_record_id
    INTO
        v_current_node_id,
        v_connected_table_id,
        v_inverse_node_id
    FROM public.master_node AS mn
    WHERE mn.ref_master_table_in_record_id = v_current_master_table_id
      AND mn.node_api_name::text = p_node_api_name;


    /*
     * ================================================================
     * 5. Validate relationship metadata
     * ================================================================
     */

    IF v_connected_table_id IS NULL
    THEN
        RAISE EXCEPTION
            'One-One Lookup node %.%.% does not have '
            'ref_master_table_in_record_id_connected configured.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23514';
    END IF;

    IF v_inverse_node_id IS NULL
    THEN
        RAISE EXCEPTION
            'One-One Lookup node %.%.% does not have '
            'ref_master_node_inverse_in_record_id configured.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23514';
    END IF;


    /*
     * ================================================================
     * 6. REF NODE
     * ================================================================
     *
     * ref_% nodes are physical nodes.
     *
     * Therefore:
     *
     *     current table
     *         +
     *     current physical column
     *         +
     *     public.record_id datatype
     *
     * must all exist.
     * ================================================================
     */

    IF p_node_api_name LIKE 'ref\_%' ESCAPE '\'
    THEN

        /*
         * ------------------------------------------------------------
         * 6.1 Resolve physical current table
         * ------------------------------------------------------------
         */

        SELECT c.oid
        INTO v_relation_oid
        FROM pg_catalog.pg_class AS c
        JOIN pg_catalog.pg_namespace AS n
            ON n.oid = c.relnamespace
        WHERE n.nspname = p_schema_name
          AND c.relname = p_table_api_name
          AND c.relkind IN ('r', 'p');

        IF v_relation_oid IS NULL
        THEN
            RAISE EXCEPTION
                'Physical table %.% does not exist for One-One Lookup ref node "%".',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '42P01';
        END IF;


        /*
         * ------------------------------------------------------------
         * 6.2 Resolve physical current column
         * ------------------------------------------------------------
         */

        SELECT a.atttypid
        INTO v_column_type_oid
        FROM pg_catalog.pg_attribute AS a
        WHERE a.attrelid = v_relation_oid
          AND a.attname = p_node_api_name
          AND a.attnum > 0
          AND NOT a.attisdropped;

        IF v_column_type_oid IS NULL
        THEN
            RAISE EXCEPTION
                'Physical column %.%.% does not exist for One-One Lookup ref node.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '42703';
        END IF;


        /*
         * ------------------------------------------------------------
         * 6.3 Resolve physical datatype
         * ------------------------------------------------------------
         */

        SELECT
            pg_catalog.format_type(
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
         * ------------------------------------------------------------
         * 6.4 Resolve underlying datatype
         * ------------------------------------------------------------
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
            END,
            CASE
                WHEN t.typtype = 'd'
                THEN t.typbasetype
                ELSE t.oid
            END
        INTO
            v_base_data_type,
            v_column_base_type_oid
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid;


        /*
         * ------------------------------------------------------------
         * 6.5 Validate physical datatype
         * ------------------------------------------------------------
         *
         * The physical type must specifically be public.record_id,
         * whose underlying type is bigint.
         * ------------------------------------------------------------
         */

        IF v_column_type_oid <> 'public.record_id'::regtype
           OR v_column_base_type_oid <> 'pg_catalog.int8'::regtype
        THEN
            RAISE EXCEPTION
                'Invalid physical datatype for %.%.%. '
                'Expected public.record_id (bigint), '
                'found physical type "%" with underlying type "%".',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_actual_data_type,
                v_base_data_type
            USING ERRCODE = '42804';
        END IF;


        /*
         * ------------------------------------------------------------
         * 6.6 Validate inverse metadata node
         * ------------------------------------------------------------
         */

        SELECT count(*)
        INTO v_count
        FROM public.master_node AS mn
        WHERE mn.in_record_id = v_inverse_node_id;

        IF v_count = 0
        THEN
            RAISE EXCEPTION
                'One-One Lookup ref node %.%.% points to missing '
                'inverse master_node in_record_id %.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_inverse_node_id
            USING ERRCODE = '23514';
        END IF;

        IF v_count > 1
        THEN
            RAISE EXCEPTION
                'Multiple master_node records found for inverse '
                'in_record_id % of %.%.%.',
                v_inverse_node_id,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '21000';
        END IF;

        SELECT
            mn.node_api_name::text,
            mn.ref_master_table_in_record_id
        INTO
            v_inverse_node_api,
            v_inverse_node_table_id
        FROM public.master_node AS mn
        WHERE mn.in_record_id = v_inverse_node_id;

        IF v_inverse_node_api NOT LIKE 'inv\_%' ESCAPE '\'
        THEN
            RAISE EXCEPTION
                'One-One Lookup ref node %.%.% must reference an '
                'inv_%% inverse node. Found "%".',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_inverse_node_api
            USING ERRCODE = '23514';
        END IF;

        IF v_inverse_node_table_id <> v_connected_table_id
        THEN
            RAISE EXCEPTION
                'Invalid One-One Lookup relationship for %.%.%. '
                'Inverse node "%" belongs to master_table %, but '
                'connected master_table is %.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_inverse_node_api,
                v_inverse_node_table_id,
                v_connected_table_id
            USING ERRCODE = '23514';
        END IF;


        /*
         * ------------------------------------------------------------
         * 6.7 Validate reciprocal relationship
         * ------------------------------------------------------------
         */

        SELECT
            mn.ref_master_table_in_record_id_connected,
            mn.ref_master_node_inverse_in_record_id
        INTO
            v_count,
            v_default_record_id
        FROM public.master_node AS mn
        WHERE mn.in_record_id = v_inverse_node_id;

        IF v_count <> v_current_master_table_id
        THEN
            RAISE EXCEPTION
                'Invalid One-One Lookup relationship for %.%.%. '
                'Inverse node "%" must connect back to master_table %, '
                'but connects to master_table %.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_inverse_node_api,
                v_current_master_table_id,
                v_count
            USING ERRCODE = '23514';
        END IF;

        IF v_default_record_id <> v_current_node_id
        THEN
            RAISE EXCEPTION
                'Invalid One-One Lookup relationship for %.%.%. '
                'Inverse node "%" must reference current node %, '
                'but references node %.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_inverse_node_api,
                v_current_node_id,
                v_default_record_id
            USING ERRCODE = '23514';
        END IF;

    END IF;


    /*
     * ================================================================
     * 7. INV NODE
     * ================================================================
     *
     * inv_% nodes are metadata-only.
     *
     * THERE MUST NOT BE A PHYSICAL COLUMN VALIDATION HERE.
     *
     * Instead:
     *
     *     inv node
     *         ↓
     *     ref_master_node_inverse_in_record_id
     *         ↓
     *     ref node
     *         ↓
     *     ref node's physical table/column
     *         ↓
     *     public.record_id
     * ================================================================
     */

    IF p_node_api_name LIKE 'inv\_%' ESCAPE '\'
    THEN

        /*
         * ------------------------------------------------------------
         * 7.1 Resolve corresponding ref node
         * ------------------------------------------------------------
         *
         * Do NOT derive the ref node name from the inv node name.
         *
         * The relationship is determined strictly through:
         *
         *     ref_master_node_inverse_in_record_id
         * ------------------------------------------------------------
         */

        SELECT count(*)
        INTO v_count
        FROM public.master_node AS mn
        WHERE mn.in_record_id = v_inverse_node_id
          AND mn.node_api_name LIKE 'ref\_%' ESCAPE '\';

        IF v_count = 0
        THEN
            RAISE EXCEPTION
                'One-One Lookup inverse node %.%.% points to '
                'in_record_id %, but the corresponding ref_ node '
                'does not exist.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_inverse_node_id
            USING ERRCODE = '23514';
        END IF;

        IF v_count > 1
        THEN
            RAISE EXCEPTION
                'Multiple ref_ One-One Lookup nodes found for '
                'inverse in_record_id %.',
                v_inverse_node_id
            USING ERRCODE = '21000';
        END IF;

        SELECT
            mn.in_record_id,
            mn.node_api_name::text,
            mn.ref_master_table_in_record_id
        INTO
            v_resolved_ref_node_id,
            v_resolved_ref_node_api,
            v_resolved_ref_table_id
        FROM public.master_node AS mn
        WHERE mn.in_record_id = v_inverse_node_id
          AND mn.node_api_name LIKE 'ref\_%' ESCAPE '\';


        /*
         * ------------------------------------------------------------
         * 7.2 Validate reciprocal relationship
         * ------------------------------------------------------------
         */

        IF v_resolved_ref_table_id <> v_connected_table_id
        THEN
            RAISE EXCEPTION
                'Invalid One-One Lookup relationship for %.%.%. '
                'Resolved ref node "%" belongs to master_table %, '
                'but connected master_table is %.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_resolved_ref_node_api,
                v_resolved_ref_table_id,
                v_connected_table_id
            USING ERRCODE = '23514';
        END IF;


        /*
         * ------------------------------------------------------------
         * 7.3 Resolve ref node's physical master_table
         * ------------------------------------------------------------
         */

        SELECT count(*)
        INTO v_count
        FROM public.master_table AS mt
        WHERE mt.in_record_id = v_resolved_ref_table_id;

        IF v_count = 0
        THEN
            RAISE EXCEPTION
                'Master table % for resolved ref node "%" does not exist.',
                v_resolved_ref_table_id,
                v_resolved_ref_node_api
            USING ERRCODE = '42704';
        END IF;

        IF v_count > 1
        THEN
            RAISE EXCEPTION
                'Multiple master_table records found for id %.',
                v_resolved_ref_table_id
            USING ERRCODE = '21000';
        END IF;

        SELECT
            mt.schema::text,
            mt.table_api_name::text
        INTO
            v_resolved_ref_schema,
            v_resolved_ref_table_api
        FROM public.master_table AS mt
        WHERE mt.in_record_id = v_resolved_ref_table_id;


        /*
         * ------------------------------------------------------------
         * 7.4 Resolve ref node's physical table
         * ------------------------------------------------------------
         */

        SELECT c.oid
        INTO v_ref_relation_oid
        FROM pg_catalog.pg_class AS c
        JOIN pg_catalog.pg_namespace AS n
            ON n.oid = c.relnamespace
        WHERE n.nspname = v_resolved_ref_schema
          AND c.relname = v_resolved_ref_table_api
          AND c.relkind IN ('r', 'p');

        IF v_ref_relation_oid IS NULL
        THEN
            RAISE EXCEPTION
                'Physical table %.% for resolved ref node "%" does not exist.',
                v_resolved_ref_schema,
                v_resolved_ref_table_api,
                v_resolved_ref_node_api
            USING ERRCODE = '42P01';
        END IF;


        /*
         * ------------------------------------------------------------
         * 7.5 Resolve ref node's physical column
         * ------------------------------------------------------------
         */

        SELECT a.atttypid
        INTO v_ref_column_type_oid
        FROM pg_catalog.pg_attribute AS a
        WHERE a.attrelid = v_ref_relation_oid
          AND a.attname = v_resolved_ref_node_api
          AND a.attnum > 0
          AND NOT a.attisdropped;

        IF v_ref_column_type_oid IS NULL
        THEN
            RAISE EXCEPTION
                'Physical column %.%.% for resolved ref node does not exist.',
                v_resolved_ref_schema,
                v_resolved_ref_table_api,
                v_resolved_ref_node_api
            USING ERRCODE = '42703';
        END IF;


        /*
         * ------------------------------------------------------------
         * 7.6 Resolve ref node physical datatype
         * ------------------------------------------------------------
         */

        SELECT
            pg_catalog.format_type(
                a.atttypid,
                a.atttypmod
            )
        INTO v_ref_actual_data_type
        FROM pg_catalog.pg_attribute AS a
        WHERE a.attrelid = v_ref_relation_oid
          AND a.attname = v_resolved_ref_node_api
          AND a.attnum > 0
          AND NOT a.attisdropped;


        /*
         * ------------------------------------------------------------
         * 7.7 Resolve underlying datatype
         * ------------------------------------------------------------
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
            END,
            CASE
                WHEN t.typtype = 'd'
                THEN t.typbasetype
                ELSE t.oid
            END
        INTO
            v_ref_base_data_type,
            v_ref_column_base_type_oid
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_ref_column_type_oid;


        /*
         * ------------------------------------------------------------
         * 7.8 Validate resolved ref physical datatype
         * ------------------------------------------------------------
         */

        IF v_ref_column_type_oid <> 'public.record_id'::regtype
           OR v_ref_column_base_type_oid <> 'pg_catalog.int8'::regtype
        THEN
            RAISE EXCEPTION
                'Invalid physical datatype for resolved ref node %.%.%. '
                'Expected public.record_id (bigint), '
                'found physical type "%" with underlying type "%".',
                v_resolved_ref_schema,
                v_resolved_ref_table_api,
                v_resolved_ref_node_api,
                v_ref_actual_data_type,
                v_ref_base_data_type
            USING ERRCODE = '42804';
        END IF;


        /*
         * ------------------------------------------------------------
         * 7.9 Validate reciprocal inverse reference
         * ------------------------------------------------------------
         */

        SELECT count(*)
        INTO v_count
        FROM public.master_node AS mn
        WHERE mn.in_record_id = v_resolved_ref_node_id
          AND mn.ref_master_node_inverse_in_record_id =
              v_current_node_id;

        IF v_count <> 1
        THEN
            RAISE EXCEPTION
                'Invalid One-One Lookup relationship for inverse node '
                '%.%.%. Resolved ref node "%" must have inverse '
                'master_node %.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_resolved_ref_node_api,
                v_current_node_id
            USING ERRCODE = '23514';
        END IF;

    END IF;


    /*
     * ================================================================
     * 8. Validate default_value
     * ================================================================
     *
     * NULL / blank = no physical default.
     *
     * Non-blank = valid bigint record ID.
     *
     * We intentionally do not check whether the referenced record
     * actually exists.
     * ================================================================
     */

    IF p_default_value IS NOT NULL
       AND btrim(p_default_value) <> ''
    THEN

        BEGIN

            v_default_record_id :=
                btrim(p_default_value)::bigint;

        EXCEPTION
            WHEN invalid_text_representation
              OR numeric_value_out_of_range
        THEN
            RAISE EXCEPTION
                'Invalid default_value "%" for One-One Lookup %.%.%. '
                'Expected a valid bigint record ID.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22003';
        END;

    END IF;


    /*
     * ================================================================
     * 9. Success
     * ================================================================
     */

    RETURN;

END;
$function$
;
