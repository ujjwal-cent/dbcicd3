-- DROP FUNCTION public.master_node_gen_pipeline_execute_v2(text, text);

CREATE OR REPLACE FUNCTION public.master_node_gen_pipeline_execute_v2(p_table_api_name text, p_node_api_name text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_node_execution_code text;
    v_target_column       text;
    v_sql                 text;
BEGIN
    ------------------------------------------------------------------
    -- 1. Validate inputs
    ------------------------------------------------------------------
    IF p_table_api_name IS NULL
       OR p_node_api_name IS NULL
       OR p_table_api_name = ''
       OR p_node_api_name = ''
    THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- 2. Fetch metadata
    ------------------------------------------------------------------
    SELECT
        n.node_execution_code,
        n.node_api_name
    INTO
        v_node_execution_code,
        v_target_column
    FROM public.master_table AS mt
    JOIN public.master_node AS n
      ON n.ref_master_table_in_record_id = mt.in_record_id
    WHERE mt.table_api_name = p_table_api_name
      AND n.node_api_name = p_node_api_name;

    ------------------------------------------------------------------
    -- 3. Validate metadata
    ------------------------------------------------------------------
    IF NOT FOUND
       OR v_node_execution_code IS NULL
       OR v_node_execution_code = ''
       OR v_target_column IS NULL
    THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- 4. Build target-table update
    ------------------------------------------------------------------
    v_sql := format(
        $fmt$
            WITH computed AS (
                %s
            )
            UPDATE public.%I AS t
               SET %I = c.node_value
              FROM computed AS c
             WHERE t.in_record_id = c.in_record_id
               AND t.%I IS DISTINCT FROM c.node_value
        $fmt$,
        v_node_execution_code,
        p_table_api_name,
        v_target_column,
        v_target_column
    );

    ------------------------------------------------------------------
    -- 5. Execute generated SQL
    ------------------------------------------------------------------
    EXECUTE v_sql;

END;
$function$
;
