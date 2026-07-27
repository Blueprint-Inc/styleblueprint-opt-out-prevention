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
--   Gate 2  roc_auc >= 0.85               (published as-is)
--   Gate 3  log_loss <= your ceiling      (calibrate to YOUR list)
--
-- Gates 1 and 2 transfer directly: a one-iteration fit is the documented
-- line-search stall (see sql/train_model.sql), and ranking quality below
-- 0.85 AUC makes decile suppression too blunt to act on.
--
-- Gate 3 does NOT transfer as a fixed number, because log loss scales with
-- your base unsubscribe rate. Express the ceiling relative to your null
-- model - the no-skill model that predicts your base rate for everyone:
--
--   null_log_loss = -(p * LN(p) + (1 - p) * LN(1 - p))
--   where p = your 30-day base unsubscribe rate in the training data.
--
-- Guidance: gate at roughly 2x your null-model log loss. A converged fit
-- with real signal lands well under the null; a ceiling near 2x the null
-- catches degenerate fits without failing honest ones on higher-churn
-- lists. Worked instance: our production ceiling is 0.25, set against a
-- roughly 2.6% 30-day base rate (null log loss about 0.12, so the ceiling
-- sits at about 2x null). At an 8% base rate the null is about 0.28, and a
-- fixed 0.25 ceiling would be unattainable - which is exactly why the
-- ceiling is published as a procedure, not a constant.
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
  2 * n.null_model_log_loss AS log_loss_ceiling,
  t.training_iterations >= 2 AS gate_iterations,
  e.roc_auc >= 0.85 AS gate_roc_auc,
  e.log_loss <= 2 * n.null_model_log_loss AS gate_log_loss,
  (
    t.training_iterations >= 2
    AND e.roc_auc >= 0.85
    AND e.log_loss <= 2 * n.null_model_log_loss
  ) AS all_gates_passed
FROM training_info t
CROSS JOIN evaluation e
CROSS JOIN null_loss n;
