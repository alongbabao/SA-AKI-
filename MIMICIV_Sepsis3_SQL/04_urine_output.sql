-- 汇总同一时点的尿量
-- 来源：https://github.com/MIT-LCP/mimic-code/blob/e3e0310d9ad49dfba7947f630a55e4c7fdfa68f2/mimic-iv/concepts_postgres/measurement/urine_output.sql
-- 仅在目标表不存在时创建，直接复用已存在的表。

CREATE TABLE IF NOT EXISTS mimiciv_derived.urine_output AS
WITH uo AS (
  SELECT
    oe.stay_id, /* patient identifiers */
    oe.charttime, /* volumes associated with urine output ITEMIDs */ /* note we consider input of GU irrigant as a negative volume */ /* GU irrigant volume in usually has a corresponding volume out */ /* so the net is often 0, despite large irrigant volumes */
    CASE WHEN oe.itemid = 227488 AND oe.value > 0 THEN -1 * oe.value ELSE oe.value END AS urineoutput
  FROM mimiciv_icu.outputevents AS oe
  WHERE
    itemid IN (
      226559, /* Foley */
      226560, /* Void */
      226561, /* Condom Cath */
      226584, /* Ileoconduit */
      226563, /* Suprapubic */
      226564, /* R Nephrostomy */
      226565, /* L Nephrostomy */
      226567, /* Straight Cath */
      226557, /* R Ureteral Stent */
      226558, /* L Ureteral Stent */
      227488, /* GU Irrigant Volume In */
      227489 /* GU Irrigant/Urine Volume Out */
    )
)
SELECT
  stay_id,
  charttime,
  SUM(urineoutput) AS urineoutput
FROM uo
GROUP BY
  stay_id,
  charttime;
