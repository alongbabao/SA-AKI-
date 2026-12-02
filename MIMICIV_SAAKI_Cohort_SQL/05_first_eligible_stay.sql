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
