# MIMIC-IV 脓毒症患者筛选与 SA-AKI 最终名单

本文件夹承接已有 mimiciv_derived.sepsis3 初始脓毒症名单。
不重新生成初始脓毒症，不重建 KDIGO 原始判定，不修改或删除任何既有数据库表。
AKI 时间来自已有 mimiciv_derived.kdigo_stages：首次 aki_stage > 0 的 charttime。

## 固定筛选条件

1. 初始 sepsis3=1，每个 stay_id 一条记录。
2. 排除缺少年龄、ICU入院/出院时间、疑似感染时间、脓毒症诊断时间者。
3. ICU 入院时年龄 >=18 岁。
4. ICU 总住院时长 >=48 小时。
5. 脓毒症诊断后至 ICU 出院 >=48 小时。
6. 在以上合格记录中，每人按 intime、stay_id 升序保留首次合格 ICU。
7. 排除首次 AKI 早于疑似感染时间的患者，得到 csl_sepsis_cohort。
8. 排除疑似感染后 [0,12] 小时发生 AKI 的患者，得到最终预测名单 csl_final_cohort。
9. 主结局为疑似感染后 (12,168] 小时首次 AKI。第7天后AKI标记为该时间窗阴性。
10. 完全没有可评估 KDIGO 阶段且没有阳性记录的患者，主结局为 NULL，不当作确认阴性。
11. 本版不额外排除 ICU 出院后 AKI，而以 aki_after_icu_discharge 标记并统计。
12. 本版只生成患者名单，不生成12小时切片、特征或训练/验证/测试集。

两个起点：diagnosis_time 用于第5条观察时间要求；infection_time 用于AKI排除、12h和7天结局。
diagnosis_time 直接承接初始名单字段，不在这里重新定义。
所有区间均比较完整时间戳，不用四舍五入后的小时数筛选。

## 与旧表的关系

原始去重 SQL 未保存，本版明确采用“先筛选时间条件，再保留首次合格住院，再排除AKI”。
这不等同“数据库中患者的首次ICU”，也不是对旧名单的完全复刻。
新脚本独立计算，不把旧表人数设为目标，不按旧名单反选。
本机验证：初始76124次/52067人；观察时间合格35534次；去重后27722人；
感染前AKI排除后22774人；预测名单20488人。
旧 sepsis_filtered 的22695人是另一结果，不能直接覆盖或宣称已完全复现。

## 执行方式一：Navicat（适合查看临时最终名单）

1. 连接本机 mimiciv 数据库。
2. 在同一个查询连接中，用UTF-8打开 RUN_ALL_NAVICAT.sql，完整运行。
3. 汇总结果只显示人数；不自动显示患者明细。
4. 同一连接内可查看临时名单：
   SELECT * FROM pg_temp.csl_final_cohort;
   或查看第7步名单：
   SELECT * FROM pg_temp.csl_sepsis_cohort;
5. 所有表为 TEMP，会话结束自动消失，不保存至业务 schema。
6. 重新运行只清理同名 pg_temp.csl_ 临时表，不动现有表。

## 执行方式二：本机 PowerShell

在本文件夹运行：
  powershell -ExecutionPolicy Bypass -File .\run_all.ps1

psql默认位置为 F:\psql\bin\psql.exe，连接 localhost:5432 / mimiciv / postgres。
脚本没有密码，运行时由psql在本机终端提示输入（不回显）。
如已配置本机密码文件或环境认证，会使用该配置。
可通过 -Psql、-DbHost、-Port、-Database、-DbUser 修改连接参数。
PowerShell运行完连接关闭，临时名单随之释放；汇总结果仍显示在终端。
本机复验若要保留汇总日志可使用终端输出重定向；不要把密码写进代码。

## 分步SQL

按文件名前缀00到11的顺序，在同一个数据库连接执行。
RUN_ALL.psql 是psql专用入口，不能直接在Navicat运行。
RUN_ALL_NAVICAT.sql 是合并后的纯SQL入口，可直接在Navicat运行。
两种入口以 REPEATABLE READ 事务读取同一数据快照。
执行失败停止；事务回滚。正常提交后临时表保留至当前连接关闭。
00_prepare.sql 的参数为默认纳排标准；修改参数后重新运行。
若调整参数，流程表的条件文字也应同步更新。

| 文件 | 用途 |
|---|---|
| 00_prepare.sql | 输入表与初始名单检查、参数、清理同名临时表 |
| 01_initial_sepsis.sql | 读取初始脓毒症名单 |
| 02_icu_and_age.sql | 关联ICU时间、年龄、排除必要字段缺失 |
| 03_aki_onset.sql | 获取首次总AKI、肌酐AKI、尿量AKI时间及评估记录数 |
| 04_time_eligibility.sql | 总ICU>=48h，诊断后ICU>=48h |
| 05_first_eligible_stay.sql | 首次合格ICU去重并关联AKI |
| 06_exclude_prior_aki.sql | 排除疑似感染前AKI，形成筛选队列 |
| 07_prediction_eligibility.sql | 排除前12h AKI |
| 08_final_cohort.sql | 最终名单、7天标签、质量标志 |
| 09_flow_and_outcomes.sql | 每步排除与分组汇总 |
| 10_verify.sql | 独立源表重算、双向名单核对、8项检查及人数守恒 |
| 11_summary.sql | 只输出汇总，无患者明细 |

## 最终名单字段

保留 subject_id、stay_id、hadm_id、infection_time、diagnosis_time、intime、outtime、age；
aki_time、first_creatinine_aki_time、first_urine_aki_time；
kdigo_record_count、assessed_record_count、positive_record_count；
hours_to_aki、any_recorded_aki_label、saaki_7d_label；
missing_aki_assessment、aki_after_icu_discharge 等核查字段。
saaki_7d_label：1=时间窗内阳性，0=未记录到该时间窗内AKI，NULL=缺少评估资料。
0标签代表在现有记录下未达到结局，不证明已连续完整观察7天。

## 已知边界

- 本文件夹依赖已存在的 kdigo_stages，其肌酐/尿量KDIGO判定本身未在本次重新审核。
- AKI按stay_id取首次记录；不补算同次住院其他stay或数据库外的既往AKI。
- 出院、死亡和检测缺失会影响结局可观察性；本版保留标志，不自动增加原方案之外的排除。
- 本包不含患者明细或数据库密码。验证报告与CSV均只有汇总数字。

## 本机重复验证

运行 verify_local.ps1，会依次执行分步入口与Navicat纯SQL入口，并比较流程、结局、核查CSV的SHA256；汇总保存在 validation_results。仅输出汇总，不导出患者名单。
