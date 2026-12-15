-- Copyright 2026 Blueprint Inc.
--
-- Licensed under the Apache License, Version 2.0 (the "License");
-- you may not use this file except in compliance with the License.
-- You may obtain a copy of the License at
--
--     http://www.apache.org/licenses/LICENSE-2.0
--
-- Unless required by applicable law or agreed to in writing, software
-- distributed under the License is distributed on an "AS IS" BASIS,
-- WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
-- See the License for the specific language governing permissions and
-- limitations under the License.

-- ===========================================================================
-- SOOP promotion gates
-- ===========================================================================
--
-- Run after sql/train_model.sql, before trusting or deploying the fit.
-- A candidate model is promotable only if ALL THREE gates pass:
--
--   Gate 1  training_iterations >= 2      (published as-is)
--   Gate 2  roc_auc >= 0.68               (v2.0.0 leak-free floor)
--   Gate 3  log_loss <= 0.62              (balanced-class ceiling under auto_class_weights)
--
-- Gates 1 and 2 transfer directly: a one-iteration fit is the documented
-- line-search stall (see sql/train_model.sql), and ranking quality below
-- 0.68 AUC on a leak-free point-in-time feature set makes decile suppression
-- too blunt to act on. (v1.0.0 published 0.85 AUC and 0.25 log loss before a
-- private-pipeline point-in-time engagement_score leak was corrected in v2.0.0.)
--
-- Under auto_class_weights = TRUE, BigQuery ML evaluates weighted log loss
-- where the no-skill coin-flip baseline is LN(2) ~= 0.693. A ceiling of 0.62
-- catches the documented 0.691 line-search stall while admitting honest
-- leak-free fits (~0.57-0.59 balanced log loss).
--
-- The full calibration procedure and troubleshooting guide are in
-- docs/training-recipe.md. Names are unqualified: run with a default
-- dataset selected or prefix soop_model / soop_training_data.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Query 1: iteration history (Gate 1 raw material).
-- One row per completed training iteration. If you see a single row with
-- loss near 0.69, you have the line-search stall - see the warning block
-- in sql/train_model.sql.
-- ---------------------------------------------------------------------------
SELECT
  iteration,
  loss,
  eval_loss,
  learning_rate,
  duration_ms
FROM ML.TRAINING_INFO(MODEL soop_model)
ORDER BY iteration;

-- ---------------------------------------------------------------------------
-- Query 2: held-out evaluation (Gates 2 and 3 raw material).
-- Because the model was trained with the CUSTOM split, ML.EVALUATE with no
-- input data scores the held-out eval rows (is_eval_split = TRUE).
-- ---------------------------------------------------------------------------
SELECT
  roc_auc,
  log_loss,
  precision,
  recall,
  accuracy,
  f1_score
FROM ML.EVALUATE(MODEL soop_model);

-- ---------------------------------------------------------------------------
-- Query 3: your null-model log loss (Gate 3 calibration).
-- Computes the base rate from your own training data and the log loss of
-- the no-skill model that predicts that rate for everyone. Your log-loss
-- ceiling is roughly 2x this number.
-- ---------------------------------------------------------------------------
SELECT
  COUNT(*) AS training_rows,
  COUNTIF(unsubscribed_in_30d = 1) AS positive_rows,
  SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*)) AS base_rate,
  -(
    SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*))
      * LN(SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*)))
    + (1 - SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*)))
      * LN(1 - SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*)))
  ) AS null_model_log_loss,
  2 * -(
    SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*))
      * LN(SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*)))
    + (1 - SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*)))
      * LN(1 - SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*)))
  ) AS suggested_log_loss_ceiling
FROM soop_training_data;

-- ---------------------------------------------------------------------------
-- Query 4: the combined gate verdict. One row; promote the model only when
-- all_gates_passed is TRUE. Adjust the log-loss ceiling multiplier (2x) if
-- you have calibrated a different one for your list.
-- ---------------------------------------------------------------------------
WITH training_info AS (
  SELECT COUNT(*) AS training_iterations
  FROM ML.TRAINING_INFO(MODEL soop_model)
),
evaluation AS (
  SELECT roc_auc, log_loss
  FROM ML.EVALUATE(MODEL soop_model)
),
null_model AS (
  SELECT
    SAFE_DIVIDE(COUNTIF(unsubscribed_in_30d = 1), COUNT(*)) AS base_rate
  FROM soop_training_data
),
null_loss AS (
  SELECT
    base_rate,
    -(base_rate * LN(base_rate) + (1 - base_rate) * LN(1 - base_rate))
      AS null_model_log_loss
  FROM null_model
)
SELECT
  t.training_iterations,
  e.roc_auc,
  e.log_loss,
  n.base_rate,
  n.null_model_log_loss,
  0.62 AS log_loss_ceiling,
  t.training_iterations >= 2 AS gate_iterations,
  e.roc_auc >= 0.68 AS gate_roc_auc,
  e.log_loss <= 0.62 AS gate_log_loss,
  (
    t.training_iterations >= 2
    AND e.roc_auc >= 0.68
    AND e.log_loss <= 0.62
  ) AS all_gates_passed
FROM training_info t
CROSS JOIN evaluation e
CROSS JOIN null_loss n;
