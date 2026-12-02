CREATE TEMP TABLE csl_flow_report ON COMMIT PRESERVE ROWS AS
WITH counts AS (
 SELECT 0 AS step,'初始脓毒症名单'::text AS condition,COUNT(*) AS records,COUNT(DISTINCT subject_id) AS patients FROM pg_temp.csl_initial_sepsis
 UNION ALL SELECT 1,'排除必要筛选字段缺失',COUNT(*),COUNT(DISTINCT subject_id) FROM pg_temp.csl_complete_cohort
 UNION ALL SELECT 2,'年龄至少18岁',COUNT(*),COUNT(DISTINCT subject_id) FROM pg_temp.csl_adult_cohort
 UNION ALL SELECT 3,'ICU总时长至少48小时',COUNT(*),COUNT(DISTINCT subject_id) FROM pg_temp.csl_icu_los48
 UNION ALL SELECT 4,'诊断后ICU观察时间至少48小时',COUNT(*),COUNT(DISTINCT subject_id) FROM pg_temp.csl_post_sepsis48
 UNION ALL SELECT 5,'每人保留最早一次合格ICU',COUNT(*),COUNT(DISTINCT subject_id) FROM pg_temp.csl_first_eligible_stay
 UNION ALL SELECT 6,'排除疑似感染前AKI',COUNT(*),COUNT(DISTINCT subject_id) FROM pg_temp.csl_sepsis_cohort
 UNION ALL SELECT 7,'排除起点后0至12小时AKI',COUNT(*),COUNT(DISTINCT subject_id) FROM pg_temp.csl_final_cohort
)
SELECT step,condition,
       CASE WHEN step=0 THEN NULL::bigint ELSE LAG(records) OVER(ORDER BY step)-records END AS excluded_records,
       records AS remaining_records,patients AS remaining_patients
FROM counts;

CREATE TEMP TABLE csl_outcome_report ON COMMIT PRESERVE ROWS AS
SELECT 0 AS item,'感染前AKI排除后：患者名单总人数'::text AS description,COUNT(*) AS patients FROM pg_temp.csl_sepsis_cohort
UNION ALL SELECT 1,'感染前AKI排除后：有AKI记录，不限7天',COUNT(*) FROM pg_temp.csl_sepsis_cohort WHERE aki_time IS NOT NULL
UNION ALL SELECT 2,'感染前AKI排除后：未记录到AKI，含无法评估者',COUNT(*) FROM pg_temp.csl_sepsis_cohort WHERE aki_time IS NULL
UNION ALL SELECT 3,'最终预测名单总人数',COUNT(*) FROM pg_temp.csl_final_cohort
UNION ALL SELECT 4,'最终名单：7天SA-AKI阳性',COUNT(*) FROM pg_temp.csl_final_cohort WHERE saaki_7d_label=1
UNION ALL SELECT 5,'最终名单：7天SA-AKI阴性标签',COUNT(*) FROM pg_temp.csl_final_cohort WHERE saaki_7d_label=0
UNION ALL SELECT 6,'最终名单：KDIGO无法评估，标签未知',COUNT(*) FROM pg_temp.csl_final_cohort WHERE saaki_7d_label IS NULL
UNION ALL SELECT 7,'最终名单：有AKI记录，不限7天',COUNT(*) FROM pg_temp.csl_final_cohort WHERE aki_time IS NOT NULL
UNION ALL SELECT 8,'最终名单：第7天后AKI（阴性标签子集）',COUNT(*) FROM pg_temp.csl_final_cohort c CROSS JOIN pg_temp.csl_parameters p WHERE aki_time>infection_time+p.outcome_hours*INTERVAL '1 hour'
UNION ALL SELECT 9,'核查：最终名单AKI在ICU出院后',COUNT(*) FROM pg_temp.csl_final_cohort WHERE aki_after_icu_discharge;
