-- DROP FUNCTION public.wrapper_default_value_data_type(text, text, text, text, text);

CREATE OR REPLACE FUNCTION public.wrapper_default_value_data_type(p_node_data_type text, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_data_type text;
BEGIN
    ------------------------------------------------------------------
    -- Normalize datatype input
    ------------------------------------------------------------------
    v_data_type := NULLIF(btrim(p_node_data_type), '');

    ------------------------------------------------------------------
    -- Validate datatype
    ------------------------------------------------------------------
    IF v_data_type IS NULL THEN
        RAISE EXCEPTION
            'Node data type cannot be NULL or empty. '
            'Schema: %, Table: %, Node: %',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Provide a supported node data type.';
    END IF;

    ------------------------------------------------------------------
    -- Dispatch default-value validation/application
    ------------------------------------------------------------------
    CASE v_data_type

        ------------------------------------------------------------------
        -- Single Line Text
        ------------------------------------------------------------------
        WHEN 'Single Line Text' THEN

            PERFORM public.default_value_001_data_type_single_line_text(
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                to_jsonb(p_default_value)
            );

        ------------------------------------------------------------------
        -- Multi Line Text
        ------------------------------------------------------------------
        WHEN 'Multi Line Text' THEN

            PERFORM public.default_value_002_data_type_multi_line_text(
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                to_jsonb(p_default_value)
            );

        ------------------------------------------------------------------
        -- Custom Number
        ------------------------------------------------------------------
        WHEN 'Custom Number' THEN

            PERFORM public.default_value_003_data_type_custom_number(
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                p_default_value
            );

        ------------------------------------------------------------------
        -- Decimal Number
        ------------------------------------------------------------------
        WHEN 'Decimal Number' THEN

            PERFORM public.default_value_004_data_type_decimal_number(
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                p_default_value
            );

        ------------------------------------------------------------------
        -- Decimal Number
        ------------------------------------------------------------------
        WHEN 'Email Address' THEN

            PERFORM public.default_value_005_data_type_email_address(
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                p_default_value
            );

        ------------------------------------------------------------------
        -- Custom Date
        ------------------------------------------------------------------
        WHEN 'Custom Date' THEN

            PERFORM public.default_value_008_data_type_custom_date(
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                p_default_value
            );

        ------------------------------------------------------------------
        -- Datetime
        ------------------------------------------------------------------
        WHEN 'Datetime' THEN

            PERFORM public.default_value_009_data_type_datetime(
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                p_default_value
            );

        ------------------------------------------------------------------
        -- Composite Phone Number
        ------------------------------------------------------------------
        WHEN 'Composite Phone Number' THEN

            PERFORM public.default_value_010_data_type_composite_phone_number(
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                p_default_value
            );

        ------------------------------------------------------------------
        -- URL Address
        ------------------------------------------------------------------

		WHEN 'URL Address' THEN
		    PERFORM public.default_value_006_data_type_url_address(
		        p_schema_name     => p_schema_name,
		        p_table_api_name  => p_table_api_name,
		        p_node_api_name   => p_node_api_name,
		        p_default_value   => p_default_value
		    );

        ------------------------------------------------------------------
        -- Address
        ------------------------------------------------------------------

		WHEN 'Address' THEN
		    PERFORM public.default_value_013_data_type_address(
		        p_schema_name     => p_schema_name,
		        p_table_api_name  => p_table_api_name,
		        p_node_api_name   => p_node_api_name,
		        p_default_value   => p_default_value
		    );

        ------------------------------------------------------------------
        -- Checkbox
        ------------------------------------------------------------------

		WHEN 'Checkbox' THEN
		    PERFORM public.default_value_015_data_type_checkbox(
		        p_schema_name     => p_schema_name,
		        p_table_api_name  => p_table_api_name,
		        p_node_api_name   => p_node_api_name,
		        p_default_value   => p_default_value
		    );

        ------------------------------------------------------------------
        -- Percentage
        ------------------------------------------------------------------

		WHEN 'Percentage' THEN
		    PERFORM public.default_value_007_data_type_percentage(
		        p_schema_name     => p_schema_name,
		        p_table_api_name  => p_table_api_name,
		        p_node_api_name   => p_node_api_name,
		        p_default_value   => p_default_value
		    );


        ------------------------------------------------------------------
        -- Timefield
        ------------------------------------------------------------------

		WHEN 'Timefield' THEN
		    PERFORM public.default_value_018_data_type_timefield(
		        p_schema_name     => p_schema_name,
		        p_table_api_name  => p_table_api_name,
		        p_node_api_name   => p_node_api_name,
		        p_default_value   => p_default_value
		    );

        ------------------------------------------------------------------
        -- Single-Select Dropdown
        ------------------------------------------------------------------

		WHEN 'Single-Select Dropdown' THEN
		    PERFORM public.default_value_016_data_type_single_select_dropdown(
		        p_schema_name     => p_schema_name,
		        p_table_api_name  => p_table_api_name,
		        p_node_api_name   => p_node_api_name,
		        p_default_value   => p_default_value
		    );

        ------------------------------------------------------------------
        -- Multi-Select Dropdown
        ------------------------------------------------------------------

		WHEN 'Multi-Select Dropdown' THEN
		    PERFORM public.default_value_017_data_type_multi_select_dropdown(
		        p_schema_name     => p_schema_name,
		        p_table_api_name  => p_table_api_name,
		        p_node_api_name   => p_node_api_name,
		        p_default_value   => p_default_value
		    );


        ------------------------------------------------------------------
        -- One-One Lookup
        ------------------------------------------------------------------

		WHEN 'One-One Lookup' THEN
		    PERFORM public.default_value_019_data_type_one_one_lookup(
		        p_schema_name     => p_schema_name,
		        p_table_api_name  => p_table_api_name,
		        p_node_api_name   => p_node_api_name,
		        p_default_value   => p_default_value
		    );

        ------------------------------------------------------------------
        -- Unsupported datatype
        ------------------------------------------------------------------
        ELSE

            RAISE EXCEPTION
                'Unsupported default-value datatype "%". '
                'Schema: %, Table: %, Node: %.',
                v_data_type,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT =
                    'Supported datatypes include '
                    'Single Line Text, Multi Line Text, and Custom Number.';

    END CASE;

EXCEPTION
    ------------------------------------------------------------------
    -- Preserve original application errors
    ------------------------------------------------------------------
    WHEN OTHERS THEN
        RAISE;
END;
$function$
;
