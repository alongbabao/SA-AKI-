-- 提取肾上腺素输注区间及剂量
-- 来源：https://github.com/MIT-LCP/mimic-code/blob/e3e0310d9ad49dfba7947f630a55e4c7fdfa68f2/mimic-iv/concepts_postgres/medication/epinephrine.sql
-- 仅在目标表不存在时创建，直接复用已存在的表。

CREATE TABLE IF NOT EXISTS mimiciv_derived.epinephrine AS
/* This query extracts dose+durations of epinephrine administration */ /* Local hospital dosage guidance: 0.2 mcg/kg/min (low) - 2 mcg/kg/min (high) */
SELECT
  stay_id,
  linkorderid, /* all rows in mcg/kg/min */
  rate AS vaso_rate,
  amount AS vaso_amount,
  starttime,
  endtime
FROM mimiciv_icu.inputevents
WHERE
  itemid = 221289 /* epinephrine */;
