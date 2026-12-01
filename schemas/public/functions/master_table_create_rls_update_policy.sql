-- DROP FUNCTION public.master_table_create_rls_update_policy(int8);

CREATE OR REPLACE FUNCTION public.master_table_create_rls_update_policy(p_master_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_schema text;
    v_table  text;
BEGIN

----------------------------------------------------------
-- Resolve metadata
----------------------------------------------------------

SELECT schema, table_api_name
INTO v_schema, v_table
FROM public.master_table
WHERE in_record_id = p_master_table_id;

IF v_schema IS NULL THEN
    RAISE EXCEPTION 'master_table id % not found', p_master_table_id;
END IF;

----------------------------------------------------------
-- Create UPDATE policy
----------------------------------------------------------

EXECUTE format($sql$

DROP POLICY IF EXISTS rls_%1$s_update ON %2$I.%1$I;

CREATE POLICY rls_%1$s_update
ON %2$I.%1$I
FOR UPDATE
USING (

COALESCE(current_setting('app.system_write', true) = 'true', false)

OR (

--------------------------------------------------
-- VALID APPLICATION
--------------------------------------------------

COALESCE(public.app_current_app_is_valid_policy_helper(), false)

AND

CASE COALESCE(public.app_scope_policy_helper(%3$L,'update'), 0)

WHEN 1 THEN TRUE

WHEN 2 THEN

COALESCE(public.app_current_user_is_valid_policy_helper(), false)

WHEN 3 THEN
(
--------------------------------------------------
-- CURRENT USER MUST ALWAYS BE VALID
--------------------------------------------------
    public.app_current_user_uuid_policy_helper() IS NOT NULL
    AND

--------------------------------------------------
-- REQUEST LEVEL OR USER LEVEL
--------------------------------------------------
	CASE
--------------------------------------------------
-- REQUEST ID IS AVAILABLE
--------------------------------------------------
	WHEN public.app_current_request_id_policy_helper() IS NOT NULL
    THEN

        EXISTS (
            SELECT 1
            FROM jsonb_array_elements_text(
                COALESCE(
                    in_ref_master_request_id->'Update',
                    '[]'::jsonb
                )
            ) AS request_ids(request_id_text)
            WHERE request_ids.request_id_text::bigint =
                public.app_current_request_id_policy_helper()
        )
--------------------------------------------------
-- REQUEST ID IS NOT AVAILABLE
--------------------------------------------------

        ELSE

            EXISTS (
                SELECT 1
                FROM jsonb_array_elements_text(
                    COALESCE(
                        in_ref_master_user_uuid->'Update',
                        '[]'::jsonb
                    )
                ) AS user_uuids(uuid_text)
                WHERE user_uuids.uuid_text::uuid =
                    public.app_current_user_uuid_policy_helper()
            )

    END

)

--------------------------------------------------
-- DEFAULT DENY
--------------------------------------------------
ELSE FALSE

END

)

);

$sql$, v_table, v_schema, v_table);

END;
$function$
;
