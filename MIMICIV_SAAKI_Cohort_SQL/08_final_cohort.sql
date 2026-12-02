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
