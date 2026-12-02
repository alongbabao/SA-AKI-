-- 用独立 CTE 从源表重算最终名单，与临时最终表做双向集合比较。
CREATE TEMP TABLE csl_independent_expected ON COMMIT PRESERVE ROWS AS
WITH eligible AS (
 SELECT s.subject_id,s.stay_id,s.suspected_infection_time AS infection_time,
        s.sepsis_diagnosis_time AS diagnosis_time,i.intime,i.outtime,
        ROW_NUMBER() OVER(PARTITION BY s.subject_id ORDER BY i.intime,s.stay_id) AS rn
 FROM mimiciv_derived.sepsis3 s
 JOIN mimiciv_icu.icustays i ON s.stay_id=i.stay_id AND s.subject_id=i.subject_id
 JOIN mimiciv_hosp.patients p ON p.subject_id=s.subject_id
 CROSS JOIN pg_temp.csl_parameters cfg
 WHERE s.sepsis3=1
   AND p.anchor_age+EXTRACT(YEAR FROM i.intime)::integer-p.anchor_year>=cfg.minimum_age
   AND s.suspected_infection_time IS NOT NULL AND s.sepsis_diagnosis_time IS NOT NULL
   AND i.outtime>=i.intime+cfg.minimum_icu_hours*INTERVAL '1 hour'
   AND i.outtime>=s.sepsis_diagnosis_time+cfg.minimum_post_diagnosis_hours*INTERVAL '1 hour'
), k AS (
 SELECT stay_id,MIN(charttime) AS aki_time
 FROM mimiciv_derived.kdigo_stages WHERE aki_stage>0 GROUP BY stay_id
)
SELECT e.subject_id,e.stay_id,e.infection_time,e.diagnosis_time,k.aki_time
FROM eligible e LEFT JOIN k USING(stay_id) CROSS JOIN pg_temp.csl_parameters p
WHERE e.rn=1 AND (k.aki_time IS NULL OR k.aki_time>e.infection_time+p.observation_hours*INTERVAL '1 hour');

CREATE TEMP TABLE csl_check_report ON COMMIT PRESERVE ROWS AS
SELECT 'final_extra_vs_independent'::text AS check_name,COUNT(*) AS violations FROM (
 SELECT subject_id,stay_id,infection_time,diagnosis_time,aki_time FROM pg_temp.csl_final_cohort
 EXCEPT SELECT * FROM pg_temp.csl_independent_expected
) x
UNION ALL SELECT 'final_missing_vs_independent',COUNT(*) FROM (
 SELECT * FROM pg_temp.csl_independent_expected
 EXCEPT SELECT subject_id,stay_id,infection_time,diagnosis_time,aki_time FROM pg_temp.csl_final_cohort
) x
UNION ALL SELECT 'duplicate_subject',COUNT(*) FROM (
 SELECT subject_id FROM pg_temp.csl_final_cohort GROUP BY subject_id HAVING COUNT(*)>1
) x
UNION ALL SELECT 'invalid_time_conditions',COUNT(*) FROM pg_temp.csl_final_cohort c CROSS JOIN pg_temp.csl_parameters p
 WHERE age<p.minimum_age OR outtime<intime+p.minimum_icu_hours*INTERVAL '1 hour'
 OR outtime<diagnosis_time+p.minimum_post_diagnosis_hours*INTERVAL '1 hour'
 OR aki_time<=infection_time+p.observation_hours*INTERVAL '1 hour'
UNION ALL SELECT 'invalid_positive_label',COUNT(*) FROM pg_temp.csl_final_cohort c CROSS JOIN pg_temp.csl_parameters p
 WHERE saaki_7d_label=1 AND NOT (
 aki_time>infection_time+p.observation_hours*INTERVAL '1 hour'
 AND aki_time<=infection_time+p.outcome_hours*INTERVAL '1 hour')
UNION ALL SELECT 'unknown_aki_mislabeled_negative',COUNT(*) FROM pg_temp.csl_final_cohort
 WHERE aki_time IS NULL AND assessed_record_count=0 AND saaki_7d_label IS NOT NULL
UNION ALL SELECT 'flow_count_increased',COUNT(*) FROM pg_temp.csl_flow_report WHERE excluded_records<0
UNION ALL SELECT 'final_ids_not_in_initial',COUNT(*) FROM pg_temp.csl_final_cohort f
 LEFT JOIN pg_temp.csl_initial_sepsis s ON f.stay_id=s.stay_id AND f.subject_id=s.subject_id
 WHERE s.stay_id IS NULL;

DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM pg_temp.csl_check_report WHERE violations<>0)
 THEN RAISE EXCEPTION '验证失败：请检查 csl_check_report'; END IF;
 IF (SELECT COUNT(*) FROM pg_temp.csl_final_cohort) <>
    (SELECT COUNT(*) FROM pg_temp.csl_final_cohort WHERE saaki_7d_label=1)
   +(SELECT COUNT(*) FROM pg_temp.csl_final_cohort WHERE saaki_7d_label=0)
   +(SELECT COUNT(*) FROM pg_temp.csl_final_cohort WHERE saaki_7d_label IS NULL)
 THEN RAISE EXCEPTION '最终分组人数不守恒'; END IF;
END $$;
