-- 对齐旧流程：AKI 排除起点使用疑似感染时间 infection_time。
-- AKI 恰好等于 infection_time 时本步骤保留，下一步排除。
CREATE TEMP TABLE csl_sepsis_cohort ON COMMIT PRESERVE ROWS AS
SELECT * FROM pg_temp.csl_with_aki
WHERE aki_time IS NULL OR aki_time>=infection_time;
