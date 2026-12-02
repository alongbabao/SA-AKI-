-- 先筛时间条件，后按患者去重。边界统一使用 >=。
CREATE TEMP TABLE csl_icu_los48 ON COMMIT PRESERVE ROWS AS
SELECT c.* FROM pg_temp.csl_adult_cohort c CROSS JOIN pg_temp.csl_parameters p
WHERE c.outtime>=c.intime+p.minimum_icu_hours*INTERVAL '1 hour';

CREATE TEMP TABLE csl_post_sepsis48 ON COMMIT PRESERVE ROWS AS
SELECT c.* FROM pg_temp.csl_icu_los48 c CROSS JOIN pg_temp.csl_parameters p
WHERE c.outtime>=c.diagnosis_time+p.minimum_post_diagnosis_hours*INTERVAL '1 hour';
