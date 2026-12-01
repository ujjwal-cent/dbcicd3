-- DROP FUNCTION public.wrapper_constraints_data_type(text, text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.wrapper_constraints_data_type(p_node_data_type text, p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
BEGIN

    ------------------------------------------------------------------
    -- Single Line Text
    ------------------------------------------------------------------
    IF p_node_data_type = 'Single Line Text'
    THEN
        PERFORM public.constraints_001_data_type_single_line_text(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Multiline Text
    ------------------------------------------------------------------
    IF p_node_data_type = 'Multiline Text'
    THEN
        PERFORM public.constraints_002_data_type_multiline_text(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Custom Number
    ------------------------------------------------------------------
    IF p_node_data_type = 'Custom Number'
    THEN
        PERFORM public.constraints_003_data_type_custom_number(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Decimal Number
    ------------------------------------------------------------------
    IF p_node_data_type = 'Decimal Number'
    THEN
        PERFORM public.constraints_004_data_type_decimal_number(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Email Address
    ------------------------------------------------------------------
    IF p_node_data_type = 'Email Address'
    THEN
        PERFORM public.constraints_005_data_type_email_address(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- URL Address
    ------------------------------------------------------------------
    IF p_node_data_type = 'URL Address'
    THEN
        PERFORM public.constraints_006_data_type_url_address(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Percentage
    ------------------------------------------------------------------
    IF p_node_data_type = 'Percentage'
    THEN
        PERFORM public.constraints_007_data_type_percentage(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Custom Date
    ------------------------------------------------------------------
    IF p_node_data_type = 'Custom Date'
    THEN
        PERFORM public.constraints_008_data_type_custom_date(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Datetime
    ------------------------------------------------------------------
    IF p_node_data_type = 'Datetime'
    THEN
        PERFORM public.constraints_009_data_type_datetime(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Phone Number
    ------------------------------------------------------------------
     IF p_node_data_type = 'Composite Phone Number'
    THEN
        PERFORM public.constraints_010_data_type_composite_phone_number(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF; 


    ------------------------------------------------------------------
    -- Multiline HTML
    ------------------------------------------------------------------
    IF p_node_data_type = 'Multiline HTML'
    THEN
        PERFORM public.constraints_011_data_type_multiline_html(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Multiline HTML Rich Text
    ------------------------------------------------------------------
    IF p_node_data_type = 'Multiline HTML Rich Text'
    THEN
        PERFORM public.constraints_012_data_type_multiline_html_rich_text(
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        );

        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Address
    ------------------------------------------------------------------

	IF p_node_data_type = 'Address' THEN
	    PERFORM public.constraints_013_data_type_address(
	        p_schema_name,
	        p_table_api_name,
	        p_node_api_name,
	        p_validation_config
	    );
	    RETURN;
	END IF;

    ------------------------------------------------------------------
    -- Timefield
    ------------------------------------------------------------------

	IF p_node_data_type = 'Timefield' THEN
	    PERFORM public.constraints_018_data_type_timefield(
	        p_schema_name,
	        p_table_api_name,
	        p_node_api_name,
	        p_validation_config
	    );
	    RETURN;
	END IF;

    ------------------------------------------------------------------
    -- Single-Select Dropdown
    ------------------------------------------------------------------

	IF p_node_data_type = 'Single-Select Dropdown' THEN
	    PERFORM public.constraints_016_data_type_single_select_dropdown(
	        p_schema_name,
	        p_table_api_name,
	        p_node_api_name,
	        p_validation_config
	    );
	    RETURN;
	END IF;

    ------------------------------------------------------------------
    -- Multi-Select Dropdown
    ------------------------------------------------------------------

	IF p_node_data_type = 'Multi-Select Dropdown' THEN
	    PERFORM public.constraints_017_data_type_multi_select_dropdown(
	        p_schema_name,
	        p_table_api_name,
	        p_node_api_name,
	        p_validation_config
	    );
	    RETURN;
	END IF;


    ------------------------------------------------------------------
    -- Unsupported datatype
    ------------------------------------------------------------------
    RETURN;

END;
$function$
;
