BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL statement_timeout='10min';
SET LOCAL lock_timeout='10s';

-- FILE: 00_prepare.sql
-- 仅清理当前连接中的同名临时表。
DROP TABLE IF EXISTS pg_temp.csl_parameters;
DROP TABLE IF EXISTS pg_temp.csl_initial_sepsis;
DROP TABLE IF EXISTS pg_temp.csl_linked_cohort;
DROP TABLE IF EXISTS pg_temp.csl_complete_cohort;
DROP TABLE IF EXISTS pg_temp.csl_adult_cohort;
DROP TABLE IF EXISTS pg_temp.csl_aki_onset;
DROP TABLE IF EXISTS pg_temp.csl_icu_los48;
DROP TABLE IF EXISTS pg_temp.csl_post_sepsis48;
DROP TABLE IF EXISTS pg_temp.csl_first_eligible_stay;
DROP TABLE IF EXISTS pg_temp.csl_with_aki;
DROP TABLE IF EXISTS pg_temp.csl_sepsis_cohort;
DROP TABLE IF EXISTS pg_temp.csl_prediction_cohort;
DROP TABLE IF EXISTS pg_temp.csl_final_cohort;
DROP TABLE IF EXISTS pg_temp.csl_flow_report;
DROP TABLE IF EXISTS pg_temp.csl_outcome_report;
DROP TABLE IF EXISTS pg_temp.csl_independent_expected;
DROP TABLE IF EXISTS pg_temp.csl_check_report;

-- 输入检查及参数。所有 csl_ 表均为会话临时表，不修改现有业务表。
DO $$
BEGIN
  IF current_database() <> 'mimiciv' THEN RAISE EXCEPTION '请连接 mimiciv 数据库'; END IF;
  IF to_regclass('mimiciv_derived.sepsis3') IS NULL
     OR to_regclass('mimiciv_derived.kdigo_stages') IS NULL
     OR to_regclass('mimiciv_icu.icustays') IS NULL
     OR to_regclass('mimiciv_hosp.patients') IS NULL
  THEN RAISE EXCEPTION '缺少 sepsis3 / kdigo_stages / icustays / patients 输入表'; END IF;
  IF EXISTS (SELECT stay_id FROM mimiciv_derived.sepsis3 WHERE sepsis3=1
             GROUP BY stay_id HAVING COUNT(*)>1)
  THEN RAISE EXCEPTION '初始名单 stay_id 重复，请先核查'; END IF;
  IF EXISTS (SELECT 1 FROM mimiciv_derived.sepsis3
             WHERE sepsis3=1 AND (stay_id IS NULL OR subject_id IS NULL))
  THEN RAISE EXCEPTION '初始名单缺少患者或 ICU 标识'; END IF;
END $$;
CREATE TEMP TABLE csl_parameters ON COMMIT PRESERVE ROWS AS
SELECT 18::integer AS minimum_age,
       48::integer AS minimum_icu_hours,
       48::integer AS minimum_post_diagnosis_hours,
       12::integer AS observation_hours,
       168::integer AS outcome_hours;


-- FILE: 01_initial_sepsis.sql
-- 直接承接初始脓毒症名单，不重建 SOFA / 感染怀疑 / sepsis3。
CREATE TEMP TABLE csl_initial_sepsis ON COMMIT PRESERVE ROWS AS
SELECT subject_id, stay_id, suspected_infection_time AS infection_time,
       sepsis_diagnosis_time AS diagnosis_time
FROM mimiciv_derived.sepsis3 WHERE sepsis3=1;
CREATE UNIQUE INDEX ON csl_initial_sepsis(stay_id);


-- FILE: 02_icu_and_age.sql
-- 年龄按 ICU 入院年份换算；两个脓毒症相关起点保持分开。
CREATE TEMP TABLE csl_linked_cohort ON COMMIT PRESERVE ROWS AS
SELECT s.*, i.hadm_id, i.intime, i.outtime,
       p.anchor_age + EXTRACT(YEAR FROM i.intime)::integer - p.anchor_year AS age,
       EXTRACT(EPOCH FROM (i.outtime-i.intime))/3600.0 AS icu_los_hours,
       EXTRACT(EPOCH FROM (i.outtime-s.diagnosis_time))/3600.0 AS post_diagnosis_hours
FROM pg_temp.csl_initial_sepsis s
LEFT JOIN mimiciv_icu.icustays i
  ON s.stay_id=i.stay_id AND s.subject_id=i.subject_id
LEFT JOIN mimiciv_hosp.patients p ON s.subject_id=p.subject_id;

CREATE TEMP TABLE csl_complete_cohort ON COMMIT PRESERVE ROWS AS
SELECT * FROM pg_temp.csl_linked_cohort
WHERE age IS NOT NULL AND intime IS NOT NULL AND outtime IS NOT NULL
  AND infection_time IS NOT NULL AND diagnosis_time IS NOT NULL;

CREATE TEMP TABLE csl_adult_cohort ON COMMIT PRESERVE ROWS AS
SELECT c.* FROM pg_temp.csl_complete_cohort c CROSS JOIN pg_temp.csl_parameters p
WHERE c.age>=p.minimum_age;


-- FILE: 03_aki_onset.sql
-- AKI 时间来源：现有 kdigo_stages，首次 aki_stage>0 的 charttime。
-- 本步骤获取时间，不重新实现/重建 KDIGO 肌酐或尿量判定。
-- 不把无 KDIGO 记录直接当成确认阴性；保留评估记录数。
-- 沿用既有来源的 stay_id 归属，不额外限制 charttime 在 ICU 内。
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM mimiciv_derived.kdigo_stages k
    JOIN pg_temp.csl_initial_sepsis s USING(stay_id)
    WHERE k.aki_stage>0 AND k.charttime IS NULL
  ) THEN RAISE EXCEPTION '存在阳性 AKI 但 charttime 缺失，不能确定起点'; END IF;
END $$;

CREATE TEMP TABLE csl_aki_onset ON COMMIT PRESERVE ROWS AS
SELECT k.stay_id,
       MIN(k.charttime) FILTER(WHERE k.aki_stage>0) AS aki_time,
       MIN(k.charttime) FILTER(WHERE k.aki_stage_creat>0) AS first_creatinine_aki_time,
       MIN(k.charttime) FILTER(WHERE k.aki_stage_uo>0) AS first_urine_aki_time,
       COUNT(*) AS kdigo_record_count,
       COUNT(k.aki_stage) AS assessed_record_count,
       COUNT(*) FILTER(WHERE k.aki_stage>0) AS positive_record_count
FROM mimiciv_derived.kdigo_stages k
JOIN pg_temp.csl_initial_sepsis s USING(stay_id)
GROUP BY k.stay_id;
CREATE UNIQUE INDEX ON csl_aki_onset(stay_id);


-- FILE: 04_time_eligibility.sql
-- 先筛时间条件，后按患者去重。边界统一使用 >=。
CREATE TEMP TABLE csl_icu_los48 ON COMMIT PRESERVE ROWS AS
SELECT c.* FROM pg_temp.csl_adult_cohort c CROSS JOIN pg_temp.csl_parameters p
WHERE c.outtime>=c.intime+p.minimum_icu_hours*INTERVAL '1 hour';

CREATE TEMP TABLE csl_post_sepsis48 ON COMMIT PRESERVE ROWS AS
SELECT c.* FROM pg_temp.csl_icu_los48 c CROSS JOIN pg_temp.csl_parameters p
WHERE c.outtime>=c.diagnosis_time+p.minimum_post_diagnosis_hours*INTERVAL '1 hour';


-- FILE: 05_first_eligible_stay.sql
-- 规则明确为“首次合格 ICU”，不是数据库中的首次 ICU。
-- 在年龄、总时长、诊断后观察时长筛选后，按 intime、stay_id 排序。
-- AKI 排除在本步骤之后，不因首次合格住院有 AKI 而回选后一次住院。
CREATE TEMP TABLE csl_first_eligible_stay ON COMMIT PRESERVE ROWS AS
SELECT * FROM (
  SELECT c.*, ROW_NUMBER() OVER(
    PARTITION BY subject_id ORDER BY intime,stay_id
  ) AS eligible_stay_rank
  FROM pg_temp.csl_post_sepsis48 c
) ranked WHERE eligible_stay_rank=1;
CREATE UNIQUE INDEX ON csl_first_eligible_stay(subject_id);

CREATE TEMP TABLE csl_with_aki ON COMMIT PRESERVE ROWS AS
SELECT c.*, a.aki_time, a.first_creatinine_aki_time, a.first_urine_aki_time,
       COALESCE(a.kdigo_record_count,0) AS kdigo_record_count,
       COALESCE(a.assessed_record_count,0) AS assessed_record_count,
       COALESCE(a.positive_record_count,0) AS positive_record_count
FROM pg_temp.csl_first_eligible_stay c
LEFT JOIN pg_temp.csl_aki_onset a USING(stay_id);


-- FILE: 06_exclude_prior_aki.sql
-- 对齐旧流程：AKI 排除起点使用疑似感染时间 infection_time。
-- AKI 恰好等于 infection_time 时本步骤保留，下一步排除。
CREATE TEMP TABLE csl_sepsis_cohort ON COMMIT PRESERVE ROWS AS
SELECT * FROM pg_temp.csl_with_aki
WHERE aki_time IS NULL OR aki_time>=infection_time;


-- FILE: 07_prediction_eligibility.sql
-- 预测名单需要完整 12h 发病前观察空间。
-- 排除 [infection_time, infection_time+12h] 内首次发生 AKI 的患者。
-- 此表仍是患者名单，不生成 24/48h 的逐窗口特征。
CREATE TEMP TABLE csl_prediction_cohort ON COMMIT PRESERVE ROWS AS
SELECT c.* FROM pg_temp.csl_sepsis_cohort c CROSS JOIN pg_temp.csl_parameters p
WHERE c.aki_time IS NULL
   OR c.aki_time>c.infection_time+p.observation_hours*INTERVAL '1 hour';


-- FILE: 08_final_cohort.sql
-- 最终名单：每人一行，保留时间、来源及质量标志。
-- 主结局：疑似感染后 (12h,168h] 内首次 AKI。
-- 未查到可评估 KDIGO 阶段且没有阳性记录：标签 NULL，不擅自判阴性。
-- ICU 出院后的 AKI 暂不排除，单独标记；这延续上一版明确的口径。
CREATE TEMP TABLE csl_final_cohort ON COMMIT PRESERVE ROWS AS
SELECT c.*,
       EXTRACT(EPOCH FROM(c.aki_time-c.infection_time))/3600.0 AS hours_to_aki,
       CASE WHEN c.aki_time IS NOT NULL THEN 1
            WHEN c.assessed_record_count>0 THEN 0 ELSE NULL END AS any_recorded_aki_label,
       CASE
         WHEN c.aki_time>c.infection_time+p.observation_hours*INTERVAL '1 hour'
          AND c.aki_time<=c.infection_time+p.outcome_hours*INTERVAL '1 hour' THEN 1
         WHEN c.aki_time IS NOT NULL OR c.assessed_record_count>0 THEN 0
         ELSE NULL
       END AS saaki_7d_label,
       c.assessed_record_count=0 AS missing_aki_assessment,
       COALESCE(c.aki_time>c.outtime,FALSE) AS aki_after_icu_discharge
FROM pg_temp.csl_prediction_cohort c CROSS JOIN pg_temp.csl_parameters p;
CREATE UNIQUE INDEX ON csl_final_cohort(subject_id);
CREATE UNIQUE INDEX ON csl_final_cohort(stay_id);
COMMENT ON TABLE pg_temp.csl_final_cohort IS
'疑似感染后(12h,168h]首次AKI；首次合格ICU；临时名单；不等同旧表完全复现';


-- FILE: 09_flow_and_outcomes.sql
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


-- FILE: 10_verify.sql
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


-- FILE: 11_summary.sql
-- 仅输出汇总，不输出患者明细。
SELECT * FROM pg_temp.csl_flow_report ORDER BY step;
SELECT * FROM pg_temp.csl_outcome_report ORDER BY item;
SELECT * FROM pg_temp.csl_check_report ORDER BY check_name;
SELECT COUNT(*) AS final_patients,
       COUNT(*) FILTER(WHERE saaki_7d_label=1) AS saaki_7d_positive,
       COUNT(*) FILTER(WHERE saaki_7d_label=0) AS saaki_7d_negative,
       COUNT(*) FILTER(WHERE saaki_7d_label IS NULL) AS aki_status_unknown
FROM pg_temp.csl_final_cohort;

COMMIT;