-- 根据心率记录确定 ICU 观测起止时间
-- 来源：https://github.com/MIT-LCP/mimic-code/blob/e3e0310d9ad49dfba7947f630a55e4c7fdfa68f2/mimic-iv/concepts_postgres/demographics/icustay_times.sql
-- 仅在目标表不存在时创建，直接复用已存在的表。

CREATE TABLE IF NOT EXISTS mimiciv_derived.icustay_times AS
/* create a table which has fuzzy boundaries on hospital admission */ /* involves first creating a lag/lead version of disch/admit time */ /* get first/last heart rate measurement during hospitalization for each stay_id */
WITH t1 AS (
  SELECT
    ce.stay_id,
    MIN(charttime) AS intime_hr,
    MAX(charttime) AS outtime_hr
  FROM mimiciv_icu.chartevents AS ce
  /* only look at heart rate */
  WHERE
    ce.itemid = 220045
  GROUP BY
    ce.stay_id
)
/* add in subject_id/hadm_id */
SELECT
  ie.subject_id,
  ie.hadm_id,
  ie.stay_id,
  t1.intime_hr,
  t1.outtime_hr
FROM mimiciv_icu.icustays AS ie
LEFT JOIN t1
  ON ie.stay_id = t1.stay_id;
