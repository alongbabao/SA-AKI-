-- 执行本文件会替换 mimiciv_derived.sepsis3。
-- 在事务中重建，创建失败时不会提交删除操作。
BEGIN;

DROP TABLE IF EXISTS mimiciv_derived.sepsis3; 
CREATE TABLE mimiciv_derived.sepsis3 AS

-- 步骤1：筛选 SOFA 评分≥2 的 ICU 时段数据
WITH sofa_score_ge2 AS (
  SELECT
    stay_id,
    starttime,
    endtime,
    respiration_24hours AS respiration,
    coagulation_24hours AS coagulation,
    liver_24hours AS liver,
    cardiovascular_24hours AS cardiovascular,
    cns_24hours AS cns,
    renal_24hours AS renal,
    sofa_24hours AS sofa_score
  FROM mimiciv_derived.sofa
  WHERE sofa_24hours >= 2
),

-- 步骤2：关联感染怀疑事件 + SOFA≥2 数据
sepsis3_candidate AS (
  SELECT
    soi.subject_id,
    soi.stay_id,
    soi.ab_id,
    soi.antibiotic,
    soi.antibiotic_time,
    soi.culture_time,
    soi.suspected_infection,
    soi.suspected_infection_time,
    soi.specimen,
    soi.positive_culture,
    ssf.starttime AS sofa_starttime,
    ssf.endtime AS sofa_endtime,
    ssf.respiration,
    ssf.coagulation,
    ssf.liver,
    ssf.cardiovascular,
    ssf.cns,
    ssf.renal,
    ssf.sofa_score,
    CASE WHEN soi.suspected_infection = 1 AND ssf.sofa_score >= 2 THEN 1 ELSE 0 END AS sepsis3,
    GREATEST(soi.suspected_infection_time, ssf.endtime) AS sepsis_onset_time,
    ROW_NUMBER() OVER (
      PARTITION BY soi.stay_id 
      ORDER BY 
        soi.suspected_infection_time NULLS FIRST,
        soi.antibiotic_time NULLS FIRST,
        soi.culture_time NULLS FIRST,
        ssf.endtime NULLS FIRST
    ) AS rn_sus
  FROM mimiciv_derived.suspicion_of_infection AS soi
  INNER JOIN sofa_score_ge2 AS ssf
    ON soi.stay_id = ssf.stay_id
    AND ssf.endtime >= soi.suspected_infection_time - INTERVAL '48 HOUR'
    AND ssf.endtime <= soi.suspected_infection_time + INTERVAL '24 HOUR'
  WHERE soi.stay_id IS NOT NULL
)

-- 步骤3：提取最早记录 + 新增总行数统计字段
SELECT
  subject_id,
  stay_id,
  ab_id,
  antibiotic,
  antibiotic_time,
  culture_time,
  suspected_infection,
  suspected_infection_time,
  specimen,
  positive_culture,
  sofa_starttime,
  sofa_endtime,
  respiration,
  coagulation,
  liver,
  cardiovascular,
  cns,
  renal,
  sofa_score,
  sepsis3,
  sepsis_onset_time AS sepsis_diagnosis_time,
  -- 新增：计算最终结果集的总行数，并展示在每一行中
  COUNT(*) OVER() AS total_sepsis_cases
FROM sepsis3_candidate
WHERE 
  rn_sus = 1 
  AND sepsis3 = 1;

COMMIT;
