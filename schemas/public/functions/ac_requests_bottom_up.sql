-- DROP FUNCTION public.ac_requests_bottom_up(int8, int8, record);

CREATE OR REPLACE FUNCTION public.ac_requests_bottom_up(p_master_table_id bigint, p_master_key_id bigint DEFAULT NULL::bigint, p_row record DEFAULT NULL::record)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$

DECLARE
    v_logs boolean := COALESCE(NULLIF(current_setting('admin.acl_logs', true), ''), 'false')::boolean;
    v_result jsonb := '{}'::jsonb;
    
    v_row_json jsonb;
    r record;
    v_parent_id bigint;
    v_parent_json jsonb;
    v_table_id    bigint;
    v_sql text;

BEGIN

v_row_json := to_jsonb(p_row);

IF v_row_json = 'null'::jsonb THEN
    v_row_json := NULL;
END IF;


    IF v_logs THEN
        RAISE NOTICE '[ac_requests_bottom_up] START table_id=%, key_id=%, by_row=%',
            p_master_table_id, p_master_key_id, (v_row_json IS NOT NULL);
    END IF;

v_table_id := COALESCE(
    NULLIF(v_row_json->>'in_ref_master_table', '')::bigint,
    p_master_table_id
);


    ------------------------------------------------------------
    -- EDGE DISCOVERY (COMMON)
    ------------------------------------------------------------
    FOR r IN
    (
        SELECT *
        FROM (

            --------------------------------------------------
            -- One-Many Lookup
            --------------------------------------------------
            SELECT
                n1.ref_master_table_in_record_id AS table_from_id,
                table_from.table_api_name        AS table_from_api_name,
                n1.node_api_name                 AS fk,
                table_to.in_record_id            AS table_to_id,
                table_to.table_api_name          AS table_to_api_name,
				m.ref_services_sku_in_record_id  AS services_sku_id,
                m.permission,
                'One-Many Lookup' AS node_data_type
            FROM master_table_access_control_services_sku m
            JOIN master_table table_to ON m.ref_master_table_in_record_id_to = table_to.in_record_id
            JOIN master_node n1 ON m.ref_master_node_in_record_id_from = n1.in_record_id
            JOIN master_table table_from ON table_from.in_record_id = n1.ref_master_table_in_record_id
            WHERE n1.node_data_type = 'One-Many Lookup'
              AND m.ref_master_table_in_record_id_to = v_table_id

            UNION ALL

            --------------------------------------------------
            -- Many-One Lookup
            --------------------------------------------------
            SELECT
                n1.ref_master_table_in_record_id AS table_from_id,
                table_from.table_api_name        AS table_from_api_name,
                n2.node_api_name                 AS fk,
                table_to.in_record_id            AS table_to_id,
                table_to.table_api_name          AS table_to_api_name,
                m.ref_services_sku_in_record_id  AS services_sku_id,
                m.permission,
                'Many-One Lookup' AS node_data_type
            FROM master_table_access_control_services_sku m
            JOIN master_table table_to ON m.ref_master_table_in_record_id_to = table_to.in_record_id
            JOIN master_node n1 ON n1.in_record_id = m.ref_master_node_in_record_id_from
            JOIN master_table table_from ON table_from.in_record_id = n1.ref_master_table_in_record_id
            JOIN master_node n2 ON n1.ref_master_node_inverse_in_record_id = n2.in_record_id
            WHERE n1.node_data_type = 'Many-One Lookup'
              AND m.ref_master_table_in_record_id_to = v_table_id


			UNION ALL


            --------------------------------------------------
            -- One-One Lookup
            --------------------------------------------------
            SELECT
                n1.ref_master_table_in_record_id AS table_from_id,
                table_from.table_api_name        AS table_from_api_name,
                n1.node_api_name                 AS fk,
                table_to.in_record_id            AS table_to_id,
                table_to.table_api_name          AS table_to_api_name,
				m.ref_services_sku_in_record_id  AS services_sku_id,
                m.permission,
                'One-One Lookup' AS node_data_type
            FROM master_table_access_control_services_sku m
            JOIN master_table table_to ON m.ref_master_table_in_record_id_to = table_to.in_record_id
            JOIN master_node n1 ON m.ref_master_node_in_record_id_from = n1.in_record_id
            JOIN master_table table_from ON table_from.in_record_id = n1.ref_master_table_in_record_id
            WHERE n1.node_data_type = 'One-One Lookup'
              AND n1.node_api_name LIKE 'ref_%'
              AND m.ref_master_table_in_record_id_to = v_table_id


            UNION ALL

            --------------------------------------------------
            -- One-One Lookup (Inverse)
            --------------------------------------------------
            SELECT
                n1.ref_master_table_in_record_id AS table_from_id,
                table_from.table_api_name        AS table_from_api_name,
                n2.node_api_name                 AS fk,
                table_to.in_record_id            AS table_to_id,
                table_to.table_api_name          AS table_to_api_name,
                m.ref_services_sku_in_record_id  AS services_sku_id,
                m.permission,
                'One-One Lookup (Inverse)' AS node_data_type
            FROM master_table_access_control_services_sku m
            JOIN master_table table_to ON m.ref_master_table_in_record_id_to = table_to.in_record_id
            JOIN master_node n1 ON n1.in_record_id = m.ref_master_node_in_record_id_from
            JOIN master_table table_from ON table_from.in_record_id = n1.ref_master_table_in_record_id
            JOIN master_node n2 ON n1.ref_master_node_inverse_in_record_id = n2.in_record_id
            WHERE n1.node_data_type = 'One-One Lookup'
	          AND n2.node_api_name LIKE 'ref_%'
              AND m.ref_master_table_in_record_id_to = v_table_id




        ) edges
    )
    LOOP

        ------------------------------------------------------------
        -- DETERMINE PARENT ID SOURCE
        ------------------------------------------------------------
        IF v_row_json IS NOT NULL THEN
            -- row mode

		IF r.node_data_type IN ('One-Many Lookup', 'One-One Lookup') THEN

            v_parent_id := NULLIF(v_row_json->>'in_record_id', '')::bigint;

        IF v_parent_id IS NULL THEN
            CONTINUE;
        END IF;


	        v_sql :=
	            'SELECT c.in_ref_master_request_id
	             FROM ' || quote_ident(r.table_from_api_name) || ' c
	             JOIN ' || quote_ident(r.table_to_api_name) || ' p
	               ON p.in_record_id = c.' || quote_ident(r.fk) || '
	             WHERE p.in_record_id = $1';

    	ELSIF r.node_data_type IN ('Many-One Lookup', 'One-One Lookup (Inverse)') THEN

		      v_parent_id := NULLIF(v_row_json->>r.fk, '')::bigint;

        IF v_parent_id IS NULL THEN
            CONTINUE;
        END IF;

        v_sql :=
            'SELECT p.in_ref_master_request_id
             FROM ' || quote_ident(r.table_from_api_name) || ' p
             WHERE p.in_record_id = $1';

	    ELSE
	        CONTINUE;
	    END IF;

        ELSE
			
            -- direct key mode
            v_parent_id := p_master_key_id;

            IF r.node_data_type IN ('One-Many Lookup','One-One Lookup') THEN

                v_sql :=
                'SELECT c.in_ref_master_request_id
                 FROM '||quote_ident(r.table_from_api_name)||' c
                 JOIN '||quote_ident(r.table_to_api_name)||' p
                   ON p.in_record_id = c.'||quote_ident(r.fk)||' 
                 WHERE p.in_record_id = $1';

            ELSIF r.node_data_type IN ('Many-One Lookup','One-One Lookup (Inverse)') THEN

                v_sql :=
                'SELECT c.in_ref_master_request_id
                 FROM '||quote_ident(r.table_from_api_name)||' c
                 JOIN '||quote_ident(r.table_to_api_name)||' p
                   ON p.'||quote_ident(r.fk)||' = c.in_record_id
                 WHERE p.in_record_id = $1';

            END IF;

            v_parent_id := p_master_key_id;

        END IF;

        ------------------------------------------------------------
        -- EXECUTE
        ------------------------------------------------------------
        EXECUTE format(
		$$
		SELECT COALESCE(
		    jsonb_object_agg(key, value),
		    '{}'::jsonb
		)
		FROM (
		    SELECT
		        key,
		        jsonb_agg(DISTINCT elem ORDER BY elem) AS value
		    FROM (
		        SELECT
		            key,
		            jsonb_array_elements_text(value)::bigint AS elem
		        FROM (
		            SELECT jsonb_array_elements(
		                COALESCE(
		                    jsonb_agg(in_ref_master_request_id)
		                        FILTER (WHERE in_ref_master_request_id IS NOT NULL),
		                    '[]'::jsonb
		                )
		            ) AS obj
		            FROM (%s) x
		        ) t
		        CROSS JOIN LATERAL jsonb_each(t.obj)
		    ) flat
		    GROUP BY key
		) final
		$$,
		v_sql
		)
		INTO v_parent_json
		USING v_parent_id;


IF v_logs THEN
    RAISE NOTICE
        '[ac_requests_bottom_up] EDGE from=%, from_id=%, to=%, to_id=%, fk=%, type=%, sku=%, source_key=%, parent_json=%',
        r.table_from_api_name,
        r.table_from_id,
        r.table_to_api_name,
        r.table_to_id,
        r.fk,
        r.node_data_type,
        r.services_sku_id,
        v_parent_id,
        v_parent_json;
END IF;
		
		/* IF v_parent_json = '{}'::jsonb THEN
		    CONTINUE;
		END IF; */


	 IF v_parent_json = '{}'::jsonb THEN
       IF v_logs THEN
        RAISE NOTICE 
        '[ac_requests_bottom_up] EMPTY DATA fk=% source_key=%',
        r.fk,
        v_parent_id;
    END IF;

      CONTINUE;
    END IF;

        ------------------------------------------------------------
        -- MERGE JSON (FULL ACL FILTER PRESERVED)
        ------------------------------------------------------------
        v_result :=
        (
            SELECT COALESCE(jsonb_object_agg(perm, ids),'{}'::jsonb)
            FROM (
                SELECT perm,
                       jsonb_agg(DISTINCT request_id ORDER BY request_id) ids
                FROM (
                    SELECT key perm,
                           jsonb_array_elements_text(value)::bigint request_id
                    FROM jsonb_each(v_result)

                    UNION ALL

                    SELECT perm_val,
                           req::bigint
                    FROM jsonb_each(v_parent_json)
                    CROSS JOIN LATERAL jsonb_array_elements_text(value) req
                    CROSS JOIN LATERAL unnest(r.permission) perm_val
                    WHERE perm_val IN ('Select','Update','Delete')
                      AND EXISTS (
                          SELECT 1
                          FROM public.requests_sku_roles r2 
                          WHERE r2.ref_requests_in_record_id = req::bigint
                            AND r2.ref_services_sku_roles_in_record_id  = r.services_sku_id
                      )
                ) merged(perm, request_id)
                GROUP BY perm
            ) final
        );

		IF v_logs THEN
	    RAISE NOTICE
	    '[ac_requests_bottom_up] MERGED fk=% => result=%',
	    r.fk,
	    v_result;
	    END IF;

    END LOOP;

    IF v_logs THEN
        RAISE NOTICE '[ac_requests_bottom_up] RESULT=%', v_result;
    END IF;

    RETURN v_result;

END;
$function$
;
