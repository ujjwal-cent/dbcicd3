-- DROP FUNCTION public.aiml_similarity_search_services_sku_roles(vector, int4, float8, float8, float8);

CREATE OR REPLACE FUNCTION public.aiml_similarity_search_services_sku_roles(p_query_embedding vector, p_top_k integer DEFAULT 10, p_similarity_threshold double precision DEFAULT 0.50, p_parent_weight double precision DEFAULT 0.60, p_child_weight double precision DEFAULT 0.40)
 RETURNS TABLE(role_id bigint, role_name text, role_description text, base_role_score numeric, microservices_score numeric, final_similarity_score numeric, matched_microservices jsonb)
 LANGUAGE plpgsql
 STABLE
AS $function$
BEGIN
    -- Validate inputs
    IF p_query_embedding IS NULL THEN
        RAISE EXCEPTION 'query_embedding cannot be NULL';
    END IF;

    IF p_top_k IS NULL OR p_top_k <= 0 THEN
        RAISE EXCEPTION 'top_k must be greater than zero';
    END IF;

    IF p_similarity_threshold IS NULL
       OR p_similarity_threshold < -1
       OR p_similarity_threshold > 1 THEN
        RAISE EXCEPTION
            'similarity_threshold must be between -1 and 1';
    END IF;

    IF p_parent_weight IS NULL
       OR p_child_weight IS NULL
       OR p_parent_weight < 0
       OR p_child_weight < 0
       OR ABS(p_parent_weight + p_child_weight - 1.0) > 0.000001 THEN
        RAISE EXCEPTION
            'parent_weight and child_weight must be non-negative and sum to 1.0';
    END IF;

    RETURN QUERY
    WITH all_roles AS (
        SELECT
            r.in_record_id AS r_id,
            r.zarthi_role::text AS role_name,
            r.description::text AS role_description,
            1.0 - (
                r.in_vector_embedding_1024 <=> p_query_embedding
            ) AS s_role
        FROM public.services_sku_roles r
        WHERE r.in_vector_embedding_1024 IS NOT NULL
		AND r.status IN ('Private Preview', 'Active')

    ),

   

ranked_microservices AS (
    SELECT
        x.r_id,
        x.ms_id,
        x.ms_name,
        x.ms_description,
        x.s_ms,
        ROW_NUMBER() OVER (
            PARTITION BY x.r_id
            ORDER BY x.s_ms DESC, x.ms_id ASC
        ) AS ms_rank
    FROM (
        SELECT
            j.ref_services_sku_roles_in_record_id AS r_id,
            ms.in_record_id AS ms_id,
            ms.microservice_name::text AS ms_name,
            ms.microservice_description::text AS ms_description,
            1.0 - (
                ms.in_vector_embedding_1024
                <=> p_query_embedding
            ) AS s_ms
        FROM public.services_sku_roles_services_sku AS j
        INNER JOIN public.services_sku AS ms
            ON ms.in_record_id =
               j.ref_services_sku_in_record_id
        WHERE j.ref_services_sku_roles_in_record_id IS NOT NULL
          AND ms.in_vector_embedding_1024 IS NOT NULL
          AND 1.0 - (
              ms.in_vector_embedding_1024
              <=> p_query_embedding
          ) >= p_similarity_threshold
    ) AS x
),



    top_m_per_role AS (
        SELECT
            rm.r_id,
            AVG(rm.s_ms) AS avg_ms_score,
            JSONB_AGG(
                JSONB_BUILD_OBJECT(
                    'microserviceId', rm.ms_id,
                    'microserviceName', rm.ms_name,
                    'microserviceDescription', rm.ms_description,
                    'similarityScore', ROUND(rm.s_ms::numeric, 4)
                )
                ORDER BY rm.s_ms DESC, rm.ms_id ASC
            ) AS matched_microservices
        FROM ranked_microservices rm
        WHERE rm.ms_rank <= 10
        GROUP BY rm.r_id
    ),

    blended AS (
        SELECT
            ar.r_id,
            ar.role_name,
            ar.role_description,
            ar.s_role AS base_role_score,

            COALESCE(tm.avg_ms_score, ar.s_role) AS microservices_score,

            (
                p_parent_weight * ar.s_role
                + p_child_weight * COALESCE(tm.avg_ms_score, ar.s_role)
            ) AS final_score,

            COALESCE(
                tm.matched_microservices,
                '[]'::jsonb
            ) AS matched_microservices

        FROM all_roles ar
        LEFT JOIN top_m_per_role tm
            ON tm.r_id = ar.r_id
    )

    SELECT
        b.r_id::bigint,
        b.role_name,
        b.role_description,
        ROUND(b.base_role_score::numeric, 4),
        ROUND(b.microservices_score::numeric, 4),
        ROUND(b.final_score::numeric, 4),
        b.matched_microservices
    FROM blended b
    ORDER BY b.final_score DESC, b.r_id ASC
    LIMIT p_top_k;
END;
$function$
;
