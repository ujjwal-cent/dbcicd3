-- DROP PROCEDURE public.insert_requests_to_data_single_row(_record_id, _record_id, _record_id);

CREATE OR REPLACE PROCEDURE public.insert_requests_to_data_single_row(IN p_ref_requests record_id[], IN p_ref_master_tables record_id[], IN p_ref_master_keys record_id[])
 LANGUAGE plpgsql
AS $procedure$
declare
    v_row_count INTEGER;

begin
    insert
    into
    public.requests_to_data (
        ref_requests_in_record_id
        ,
        ref_master_table_in_record_id
        ,
        ref_master_key_in_record_id
    )
    select
    *
from
    unnest(
        p_ref_requests,
        p_ref_master_tables,
        p_ref_master_keys
    )
    on
    conflict (
        ref_requests_in_record_id
        ,
        ref_master_table_in_record_id
        ,
        ref_master_key_in_record_id
    )
    do nothing;

get diagnostics v_row_count = ROW_COUNT;

raise notice '% row(s) inserted successfully.'
, v_row_count;
end;

$procedure$
;
