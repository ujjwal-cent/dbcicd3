-- DROP FUNCTION public.check_node_api_name_is_unique_constraint();

CREATE OR REPLACE FUNCTION public.check_node_api_name_is_unique_constraint()
 RETURNS TABLE(master_node_id bigint, table_schema text, table_api_name text, node_api_name text, node_data_type text, current_is_unique boolean, detected_is_unique boolean, unique_constraint_count bigint, has_duplicate_unique_constraint boolean, unique_types text, object_names text, validation_status text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

    WITH physical_uniqueness AS (
        SELECT
            mn.in_record_id AS master_node_id,
            mt."schema"::text AS table_schema,
            mt.table_api_name::text AS table_api_name,
            mn.node_api_name::text AS node_api_name,
            mn.node_data_type::text AS node_data_type,
            mn.is_unique AS current_is_unique,

            COUNT(c.oid) AS unique_constraint_count,

            EXISTS (
                SELECT 1
                FROM pg_constraint AS con
                WHERE con.conrelid = cls.oid
                  AND con.contype = 'u'
                  AND con.conkey = ARRAY[att.attnum]::smallint[]
            ) AS detected_is_unique,

            STRING_AGG(
                'UNIQUE CONSTRAINT',
                ', '
                ORDER BY c.conname
            ) AS unique_types,

            STRING_AGG(
                c.conname,
                ', '
                ORDER BY c.conname
            ) AS object_names

        FROM public.master_node AS mn

        JOIN public.master_table AS mt
            ON mt.in_record_id =
               mn.ref_master_table_in_record_id

        JOIN pg_namespace AS nsp
            ON nsp.nspname = mt."schema"::name

        JOIN pg_class AS cls
            ON cls.relnamespace = nsp.oid
           AND cls.relname = mt.table_api_name::name
           AND cls.relkind IN ('r', 'p')

        JOIN pg_attribute AS att
            ON att.attrelid = cls.oid
           AND att.attname = mn.node_api_name::name
           AND att.attnum > 0
           AND NOT att.attisdropped

        LEFT JOIN LATERAL (
            SELECT
                con.oid,
                con.conname
            FROM pg_constraint AS con
            WHERE con.conrelid = cls.oid
              AND con.contype = 'u'
              AND con.conkey = ARRAY[att.attnum]::smallint[]
        ) AS c
            ON true

        GROUP BY
            mn.in_record_id,
            mt."schema",
            mt.table_api_name,
            mn.node_api_name,
            mn.node_data_type,
            mn.is_unique,
            cls.oid,
            att.attnum
    )

    SELECT
        master_node_id,
        table_schema,
        table_api_name,
        node_api_name,
        node_data_type,
        current_is_unique,
        detected_is_unique,
        unique_constraint_count,

        unique_constraint_count > 1
            AS has_duplicate_unique_constraint,

        unique_types,
        object_names,

        CASE
            WHEN current_is_unique IS NOT DISTINCT FROM detected_is_unique
                THEN 'MATCHED'
            ELSE 'MISMATCH'
        END AS validation_status

    FROM physical_uniqueness

    WHERE detected_is_unique = true

    ORDER BY
        table_schema,
        table_api_name,
        node_api_name,
        master_node_id;

$function$
;
