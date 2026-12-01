# MIMIC-IV 脓毒症初始队列 SQL

使用 PostgreSQL，从已导入的 MIMIC-IV 原始表生成初始 Sepsis-3 队列。最终表为 `mimiciv_derived.sepsis3`，每个符合条件的 `stay_id` 保留一行。

## 在 Navicat 中执行

1. 连接你的 `mimiciv` 数据库。将 ZIP 解压，使用 UTF-8 打开编号 SQL，按 `00` → `24` 顺序逐个执行。先等待当前文件执行成功，再运行下一个文件。
2. `01`–`20` 和 `22` 使用 `CREATE TABLE IF NOT EXISTS`。已有的同名表会被直接复用，其定义和数据也会影响最终结果。若需要从原始表完整复算，请使用仅导入原始表的新数据库，或在重跑前自行备份并确认要替换哪些衍生表。
3. `21_sofa_indexes.sql` 是可选性能步骤。从头计算 SOFA 时建议执行。若复用了已有表且无索引创建权限，或已有等效索引，可跳过这一步。
4. 如果 `mimiciv_derived.suspicion_of_infection` 和 `mimiciv_derived.sofa` 已经齐全，可以直接运行 `23_sepsis.sql` 和 `24_verify.sql`。**第 23 步会在事务中替换既有 `mimiciv_derived.sepsis3`**，有需要请先备份。如果发现其他视图依赖该表，PostgreSQL 会拒绝删除，脚本未使用 `CASCADE`。

## SQL 执行顺序与依赖

| 文件 | 主要输入 | 产出或用途 |
| --- | --- | --- |
| `00_prepare.sql` | 七张原始表 | 检查输入表并准备 `mimiciv_derived` schema |
| `01_icustay_times.sql` | `icu.chartevents`、`icu.icustays` | 根据心率记录确定 ICU 观测起止时间 |
| `02_icustay_hourly.sql` | `icustay_times` | 展开 ICU 小时网格 |
| `03_weight_durations.sql` | `icu.chartevents`、`icu.icustays` | 提取用于尿量标准化的体重及其有效区间 |
| `04_urine_output.sql` | `icu.outputevents` | 汇总同一时点的尿量 |
| `05_urine_output_rate.sql` | `urine_output`、`weight_durations`、`icu.chartevents`、`icu.icustays` | 计算滚动尿量及体重标准化尿量率 |
| `06_gcs.sql` | `icu.chartevents` | 提取 GCS 评分 |
| `07_vitalsign.sql` | `icu.chartevents` | 提取生命体征供 SOFA 使用 |
| `08_chemistry.sql` | `hosp.labevents` | 提取生化检验，SOFA 使用肌酐 |
| `09_complete_blood_count.sql` | `hosp.labevents` | 提取血常规，SOFA 使用血小板计数 |
| `10_enzyme.sql` | `hosp.labevents` | 提取相关检验，SOFA 使用总胆红素 |
| `11_bg.sql` | `hosp.labevents`、`icu.chartevents` | 整理血气检验与氧合信息 |
| `12_ventilator_setting.sql` | `icu.chartevents` | 提取通气设备参数 |
| `13_oxygen_delivery.sql` | `icu.chartevents` | 提取供氧设备及流量记录 |
| `14_ventilation.sql` | `oxygen_delivery`、`ventilator_setting` | 构建通气状态及起止区间 |
| `15_dopamine.sql` | `icu.inputevents` | 提取多巴胺输注区间及剂量 |
| `16_dobutamine.sql` | `icu.inputevents` | 提取多巴酚丁胺输注区间及剂量 |
| `17_epinephrine.sql` | `icu.inputevents` | 提取肾上腺素输注区间及剂量 |
| `18_norepinephrine.sql` | `icu.inputevents` | 提取去甲肾上腺素输注区间及剂量 |
| `19_antibiotic.sql` | `hosp.prescriptions`、`icu.icustays` | 按官方药名关键词和给药途径提取抗生素处方 |
| `20_suspicion_of_infection.sql` | `antibiotic`、`hosp.microbiologyevents` | 配对抗生素与培养，生成疑似感染事件 |
| `21_sofa_indexes.sql` | SOFA 使用的 13 张上游衍生表 | 建立小时级 SOFA 连接所需的索引（可选） |
| `22_sofa.sql` | `bg`、`chemistry`、`complete_blood_count`、`dobutamine`、`dopamine`、`enzyme`、`epinephrine`、`gcs`、`icustay_hourly`、`norepinephrine`、`urine_output_rate`、`ventilation`、`vitalsign`、`icu.icustays` | 计算小时级 SOFA 和过去 24 小时的各分项及总分 |
| `23_sepsis.sql` | `suspicion_of_infection`、`sofa` | 执行上传的提取逻辑，重建最终 mimiciv_derived.sepsis3 |
| `24_verify.sql` | `sepsis3` | 统计 ICU stay 数、独立患者数和异常记录，查看输出示例 |

## 初始队列的时间和计数口径

- 第 20 步按官方逻辑配对抗生素和微生物培养。培养先发生时，在之后 72 小时内匹配抗生素。抗生素先发生时，在之后 24 小时内匹配培养。只有培养日期时，按官方代码的日期条件匹配。培养阳性不是纳入条件。
- 第 22 步对六个 SOFA 分项分别取过去 24 小时的最差分值，再求和。第 23 步将总分 ≥ 2 的记录与同一 `stay_id` 的疑似感染事件匹配，要求 SOFA 窗口结束时间落在疑似感染前 48 小时至后 24 小时，含两端。这个阈值沿用该实现的基线 SOFA 为 0 的假设。
- 第 23 步按原 SQL 依次用疑似感染时间、抗生素时间、培养时间、SOFA 结束时间排序，每个 `stay_id` 取首条并要求 `sepsis3 = 1`。随后用 `GREATEST(suspected_infection_time, sofa_endtime)` 计算 `sepsis_diagnosis_time`。
- `total_sepsis_cases` 是结果的总行数，也就是入选的 ICU stay 数，重复显示在每一行。独立患者数用 `COUNT(DISTINCT subject_id)`，以第 24 步的 `sepsis_patients` 为准。
- 队列用于后续 SA-AKI 研究。首次 ICU stay 筛选、AKI 判定和预测切片都在这套初始提取之后。

## 来源与版本

- 官方上游使用 MIT-LCP/mimic-code 的 PostgreSQL 实现，固定提交 `e3e0310d9ad49dfba7947f630a55e4c7fdfa68f2`。每个上游文件的顶部注明源文件地址。上游 SQL 查询主体沿用官方代码，建表改为缺失时创建，索引改为缺失时创建。
- 第 23 步的表结构、筛选、排序和时间定义取自你上传的 `sepsis(1).sql`，外层增加事务。官方的 `sepsis3.sql` 可用于对照，其输出字段和你这份脚本有所不同。
- 旧环境使用的 MIMIC-IV 数据版本与官方脚本版本尚未确认。如果需要复现历史人数，请保持原始数据版本一致，并核对是否复用了同一版本的上游表。

[MIMIC-IV PostgreSQL concepts](https://github.com/MIT-LCP/mimic-code/blob/e3e0310d9ad49dfba7947f630a55e4c7fdfa68f2/mimic-iv/concepts_postgres/postgres-make-concepts.sql) · [官方 Sepsis-3 SQL](https://github.com/MIT-LCP/mimic-code/blob/e3e0310d9ad49dfba7947f630a55e4c7fdfa68f2/mimic-iv/concepts_postgres/sepsis/sepsis3.sql)
