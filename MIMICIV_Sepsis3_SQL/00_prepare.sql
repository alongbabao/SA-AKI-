-- 检查 MIMIC-IV 原始表是否已经导入，再准备输出 schema。
DO $$
DECLARE
    missing_tables text;
BEGIN
    SELECT string_agg(name, ', ' ORDER BY name)
    INTO missing_tables
    FROM (VALUES
        ('mimiciv_hosp.labevents'),
        ('mimiciv_hosp.microbiologyevents'),
        ('mimiciv_hosp.prescriptions'),
        ('mimiciv_icu.chartevents'),
        ('mimiciv_icu.icustays'),
        ('mimiciv_icu.inputevents'),
        ('mimiciv_icu.outputevents')
    ) AS expected(name)
    WHERE to_regclass(name) IS NULL;

    IF missing_tables IS NOT NULL THEN
        RAISE EXCEPTION '缺少 MIMIC-IV 原始表：%', missing_tables;
    END IF;
END
$$;

CREATE SCHEMA IF NOT EXISTS mimiciv_derived;
