-- 仅输出汇总，不输出患者明细。
SELECT * FROM pg_temp.csl_flow_report ORDER BY step;
SELECT * FROM pg_temp.csl_outcome_report ORDER BY item;
SELECT * FROM pg_temp.csl_check_report ORDER BY check_name;
SELECT COUNT(*) AS final_patients,
       COUNT(*) FILTER(WHERE saaki_7d_label=1) AS saaki_7d_positive,
       COUNT(*) FILTER(WHERE saaki_7d_label=0) AS saaki_7d_negative,
       COUNT(*) FILTER(WHERE saaki_7d_label IS NULL) AS aki_status_unknown
FROM pg_temp.csl_final_cohort;
