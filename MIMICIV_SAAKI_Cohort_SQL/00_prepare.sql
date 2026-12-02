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
