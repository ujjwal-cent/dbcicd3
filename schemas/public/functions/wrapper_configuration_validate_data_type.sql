-- DROP FUNCTION public.wrapper_configuration_validate_data_type(text, text, jsonb, text, text, text, _text);

CREATE OR REPLACE FUNCTION public.wrapper_configuration_validate_data_type(p_node_data_type text, p_default_value text, p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_dropdown_values text[] DEFAULT NULL::text[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$

DECLARE

    v_node_data_type text;
    v_schema_name    text;
    v_table_api_name text;
    v_node_api_name  text;

BEGIN

    /*
     * ============================================================
     * 1. Normalize input
     * ============================================================
     */

    v_node_data_type := NULLIF(btrim(p_node_data_type), '');
    v_schema_name    := NULLIF(btrim(p_schema_name), '');
    v_table_api_name := NULLIF(btrim(p_table_api_name), '');
    v_node_api_name  := NULLIF(btrim(p_node_api_name), '');


    /*
     * ============================================================
     * 2. Validate required metadata
     * ============================================================
     */

    IF v_node_data_type IS NULL THEN

        RAISE EXCEPTION
            'Node data type is required.'
            USING
                ERRCODE = '22023',
                HINT = 'Provide a valid node data type.';

    END IF;


    IF v_schema_name IS NULL THEN

        RAISE EXCEPTION
            'Schema name is required.'
            USING
                ERRCODE = '22023',
                HINT = 'Provide the target schema name.';

    END IF;


    IF v_table_api_name IS NULL THEN

        RAISE EXCEPTION
            'Table API name is required.'
            USING
                ERRCODE = '22023',
                HINT = 'Provide the target table API name.';

    END IF;


    IF v_node_api_name IS NULL THEN

        RAISE EXCEPTION
            'Node API name is required.'
            USING
                ERRCODE = '22023',
                HINT = 'Provide the target node API name.';

    END IF;


    /*
     * ============================================================
     * 3. Dispatch validation by node data type
     * ============================================================
     */

    CASE v_node_data_type


        /*
         * ========================================================
         * Single Line Text
         * ========================================================
         */

        WHEN 'Single Line Text' THEN

            PERFORM public.configuration_validate_001_single_line_text_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Multiline Text
         * ========================================================
         */

        WHEN 'Multiline Text' THEN

            PERFORM public.configuration_validate_002_multi_line_text_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Multiline HTML
         * ========================================================
         */

        WHEN 'Multiline HTML' THEN

            PERFORM public.configuration_validate_011_multiline_html_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name
            );


        /*
         * ========================================================
         * Multiline HTML Rich Text
         * ========================================================
         */

        WHEN 'Multiline HTML Rich Text' THEN

            PERFORM public.configuration_validate_012_multiline_html_rich_text_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name
            );


        /*
         * ========================================================
         * Custom Number
         * ========================================================
         */

        WHEN 'Custom Number' THEN

            PERFORM public.configuration_validate_003_custom_number_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Decimal Number
         * ========================================================
         */

        WHEN 'Decimal Number' THEN

            PERFORM public.configuration_validate_004_decimal_number_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );

        /*
         * ========================================================
         * Email Address
         * ========================================================
         */

        WHEN 'Email Address' THEN

            PERFORM public.configuration_validate_005_email_address_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Custom Date
         * ========================================================
         */

        WHEN 'Custom Date' THEN

            PERFORM public.configuration_validate_008_custom_date_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Datetime
         * ========================================================
         */

        WHEN 'Datetime' THEN

            PERFORM public.configuration_validate_009_datetime_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Composite Phone Number
         * ========================================================
         */

        WHEN 'Composite Phone Number' THEN

            PERFORM public.configuration_validate_010_composite_phone_number_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * URL Address
         * ========================================================
         */

        WHEN 'URL Address' THEN

            PERFORM public.configuration_validate_006_url_address_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Address
         * ========================================================
         */

        WHEN 'Address' THEN

            PERFORM public.configuration_validate_013_address_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Checkbox
         * ========================================================
         */

        WHEN 'Checkbox' THEN

            PERFORM public.configuration_validate_015_checkbox_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name
            );


        /*
         * ========================================================
         * Percentage
         * ========================================================
         */

        WHEN 'Percentage' THEN

            PERFORM public.configuration_validate_007_percentage_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Timefield
         * ========================================================
         */

        WHEN 'Timefield' THEN

            PERFORM public.configuration_validate_018_timefield_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Single-Select Dropdown
         * ========================================================
         */

        WHEN 'Single-Select Dropdown' THEN

            PERFORM public.configuration_validate_016_single_select_dropdown_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value,
                p_dropdown_values   => p_dropdown_values
            );


        /*
         * ========================================================
         * Multi-Select Dropdown
         * ========================================================
         */

        WHEN 'Multi-Select Dropdown' THEN

            PERFORM public.configuration_validate_017_multi_select_dropdown_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value,
                p_dropdown_values   => p_dropdown_values
            );



        /*
         * ========================================================
         * One-One Lookup
         * ========================================================
         */

        WHEN 'One-One Lookup' THEN

            PERFORM public.configuration_validate_019_one_one_lookup_data_type(
                p_validation_config => p_validation_config,
                p_schema_name       => v_schema_name,
                p_table_api_name    => v_table_api_name,
                p_node_api_name     => v_node_api_name,
                p_default_value     => p_default_value
            );


        /*
         * ========================================================
         * Unsupported data type
         * ========================================================
         */

        ELSE

            RAISE EXCEPTION
                'Unsupported node data type "%". '
                'Schema: %, Table: %, Node: %.',
                v_node_data_type,
                v_schema_name,
                v_table_api_name,
                v_node_api_name
                USING
                    ERRCODE = '22023',
                    HINT =
                        'Add a configuration validator for this node data type '
                        'before enabling it in metadata.';

    END CASE;

END;

$function$
;
