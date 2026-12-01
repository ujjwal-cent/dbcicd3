-- DROP FUNCTION public.master_table_create_rls_select_policy(int8);

CREATE OR REPLACE FUNCTION public.master_table_create_rls_select_policy(p_master_table_id bigint)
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
-- Create SELECT policy
----------------------------------------------------------

EXECUTE format($sql$

DROP POLICY IF EXISTS rls_%1$s_select ON %2$I.%1$I;

CREATE POLICY rls_%1$s_select
ON %2$I.%1$I
FOR SELECT
USING (

--------------------------------------------------
-- SYSTEM OVERRIDE
--------------------------------------------------

COALESCE(current_setting('app.system_write', true) = 'true', false)

OR (

--------------------------------------------------
-- VALID APPLICATION
--------------------------------------------------

COALESCE(public.app_current_app_is_valid_policy_helper(), false)

AND

--------------------------------------------------
-- PERMISSION RESOLUTION
--------------------------------------------------

CASE COALESCE(public.app_scope_policy_helper(%3$L,'select'), 0)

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
                        in_ref_master_request_id->'Select',
                        '[]'::jsonb
                    )
                ) AS request_id
                WHERE request_id::bigint =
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
                        in_ref_master_user_uuid->'Select',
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
