-- 核对入选的 ICU stay 数和独立患者数。
-- 有结果时，两个 total_sepsis_cases 汇总值应等于 sepsis_rows。
-- 所有以 invalid_ 或 duplicate_ 开头的统计值应为 0。
SELECT
    COUNT(*) AS sepsis_rows,
    COUNT(DISTINCT stay_id) AS sepsis_icu_stays,
    COUNT(DISTINCT subject_id) AS sepsis_patients,
    COUNT(stay_id) - COUNT(DISTINCT stay_id) AS duplicate_stay_rows,
    COUNT(*) FILTER (WHERE stay_id IS NULL OR subject_id IS NULL) AS invalid_id_rows,
    COUNT(*) FILTER (
        WHERE sepsis3 IS DISTINCT FROM 1
           OR suspected_infection IS DISTINCT FROM 1
           OR sofa_score IS NULL
           OR sofa_score < 2
    ) AS invalid_case_rows,
    COUNT(*) FILTER (
        WHERE suspected_infection_time IS NULL
           OR sofa_endtime IS NULL
           OR sofa_endtime NOT BETWEEN suspected_infection_time - INTERVAL '48 hours'
                                   AND suspected_infection_time + INTERVAL '24 hours'
           OR sepsis_diagnosis_time IS DISTINCT FROM GREATEST(suspected_infection_time, sofa_endtime)
    ) AS invalid_time_rows,
    COUNT(*) FILTER (WHERE total_sepsis_cases IS NULL) AS invalid_total_rows,
    MIN(total_sepsis_cases) AS min_total_sepsis_cases,
    MAX(total_sepsis_cases) AS max_total_sepsis_cases
FROM mimiciv_derived.sepsis3;

-- 抽查原字段，让疑似感染时间、SOFA 时间、派生诊断时间并排显示。
SELECT
    subject_id,
    stay_id,
    antibiotic,
    antibiotic_time,
    culture_time,
    suspected_infection_time,
    sofa_starttime,
    sofa_endtime,
    sofa_score,
    sepsis_diagnosis_time,
    total_sepsis_cases
FROM mimiciv_derived.sepsis3
ORDER BY stay_id
LIMIT 20;
