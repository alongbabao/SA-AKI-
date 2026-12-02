-- 年龄按 ICU 入院年份换算；两个脓毒症相关起点保持分开。
CREATE TEMP TABLE csl_linked_cohort ON COMMIT PRESERVE ROWS AS
SELECT s.*, i.hadm_id, i.intime, i.outtime,
       p.anchor_age + EXTRACT(YEAR FROM i.intime)::integer - p.anchor_year AS age,
       EXTRACT(EPOCH FROM (i.outtime-i.intime))/3600.0 AS icu_los_hours,
       EXTRACT(EPOCH FROM (i.outtime-s.diagnosis_time))/3600.0 AS post_diagnosis_hours
FROM pg_temp.csl_initial_sepsis s
LEFT JOIN mimiciv_icu.icustays i
  ON s.stay_id=i.stay_id AND s.subject_id=i.subject_id
LEFT JOIN mimiciv_hosp.patients p ON s.subject_id=p.subject_id;

CREATE TEMP TABLE csl_complete_cohort ON COMMIT PRESERVE ROWS AS
SELECT * FROM pg_temp.csl_linked_cohort
WHERE age IS NOT NULL AND intime IS NOT NULL AND outtime IS NOT NULL
  AND infection_time IS NOT NULL AND diagnosis_time IS NOT NULL;

CREATE TEMP TABLE csl_adult_cohort ON COMMIT PRESERVE ROWS AS
SELECT c.* FROM pg_temp.csl_complete_cohort c CROSS JOIN pg_temp.csl_parameters p
WHERE c.age>=p.minimum_age;
