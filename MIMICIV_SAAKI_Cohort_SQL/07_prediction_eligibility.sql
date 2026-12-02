-- 预测名单需要完整 12h 发病前观察空间。
-- 排除 [infection_time, infection_time+12h] 内首次发生 AKI 的患者。
-- 此表仍是患者名单，不生成 24/48h 的逐窗口特征。
CREATE TEMP TABLE csl_prediction_cohort ON COMMIT PRESERVE ROWS AS
SELECT c.* FROM pg_temp.csl_sepsis_cohort c CROSS JOIN pg_temp.csl_parameters p
WHERE c.aki_time IS NULL
   OR c.aki_time>c.infection_time+p.observation_hours*INTERVAL '1 hour';
