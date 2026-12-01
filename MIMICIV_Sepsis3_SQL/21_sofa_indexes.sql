-- 可选。为 SOFA 计算常用的连接字段补建索引。
-- 来源：https://github.com/MIT-LCP/mimic-code/blob/e3e0310d9ad49dfba7947f630a55e4c7fdfa68f2/mimic-iv/concepts_postgres/postgres-concept-index.sql
-- 保留已有同名索引，索引列与官方脚本一致。

CREATE INDEX IF NOT EXISTS icustay_hourly_idx01
    ON mimiciv_derived.icustay_hourly (stay_id);

CREATE INDEX IF NOT EXISTS vitalsign_idx01
    ON mimiciv_derived.vitalsign (stay_id, charttime);

CREATE INDEX IF NOT EXISTS gcs_idx01
    ON mimiciv_derived.gcs (stay_id, charttime);

CREATE INDEX IF NOT EXISTS urine_output_rate_idx01
    ON mimiciv_derived.urine_output_rate (stay_id, charttime);

CREATE INDEX IF NOT EXISTS chemistry_idx01
    ON mimiciv_derived.chemistry (hadm_id, charttime);

CREATE INDEX IF NOT EXISTS complete_blood_count_idx01
    ON mimiciv_derived.complete_blood_count (hadm_id, charttime);

CREATE INDEX IF NOT EXISTS enzyme_idx01
    ON mimiciv_derived.enzyme (hadm_id, charttime);

CREATE INDEX IF NOT EXISTS bg_idx01
    ON mimiciv_derived.bg (subject_id, charttime);

CREATE INDEX IF NOT EXISTS ventilation_idx01
    ON mimiciv_derived.ventilation (stay_id, starttime, endtime);

CREATE INDEX IF NOT EXISTS epinephrine_idx01
    ON mimiciv_derived.epinephrine (stay_id, starttime, endtime);

CREATE INDEX IF NOT EXISTS norepinephrine_idx01
    ON mimiciv_derived.norepinephrine (stay_id, starttime, endtime);

CREATE INDEX IF NOT EXISTS dopamine_idx01
    ON mimiciv_derived.dopamine (stay_id, starttime, endtime);

CREATE INDEX IF NOT EXISTS dobutamine_idx01
    ON mimiciv_derived.dobutamine (stay_id, starttime, endtime);
