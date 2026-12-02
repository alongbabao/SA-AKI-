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
