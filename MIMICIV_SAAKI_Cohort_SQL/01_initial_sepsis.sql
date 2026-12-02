-- 直接承接初始脓毒症名单，不重建 SOFA / 感染怀疑 / sepsis3。
CREATE TEMP TABLE csl_initial_sepsis ON COMMIT PRESERVE ROWS AS
SELECT subject_id, stay_id, suspected_infection_time AS infection_time,
       sepsis_diagnosis_time AS diagnosis_time
FROM mimiciv_derived.sepsis3 WHERE sepsis3=1;
CREATE UNIQUE INDEX ON csl_initial_sepsis(stay_id);
