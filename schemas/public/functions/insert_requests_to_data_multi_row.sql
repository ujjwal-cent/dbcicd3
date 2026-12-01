-- DROP PROCEDURE public.insert_requests_to_data_multi_row(record_id, record_id, record_id);

CREATE OR REPLACE PROCEDURE public.insert_requests_to_data_multi_row(IN p_ref_requests_in_record_id record_id, IN p_ref_master_table_in_record_id record_id, IN p_ref_master_key_in_record_id record_id)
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
values (
        p_ref_requests_in_record_id
    ,
        p_ref_master_table_in_record_id
    ,
        p_ref_master_key_in_record_id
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

if v_row_count = 0 then
        raise notice 'Data already exists in requests_to_data';
else
        raise notice 'Data inserted successfully';
end if;
end;

$procedure$
;
