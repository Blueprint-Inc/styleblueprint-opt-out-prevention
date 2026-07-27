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
-- SOOP model training
-- ===========================================================================
--
-- Trains the opt-out propensity model over soop_training_data (built by
-- sql/feature_build.sql). The OPTIONS block below is the production
-- configuration, verbatim: logistic regression, class weighting for the
-- rare positive label, L2 regularization, global explanations, and the
-- deterministic custom eval split carried in by the is_eval_split column.
--
-- Table and model names are unqualified: run with a default dataset
-- selected, or prefix soop_model and soop_training_data with your
-- project.dataset. Training takes minutes, not seconds.
--
-- After training, ALWAYS run sql/evaluate_gates.sql before trusting or
-- deploying the fit. Read the warning below for why.
--
-- ===========================================================================
-- WARNING: ls_init_learn_rate = 1.0 is load-bearing. Read this before
-- removing or "simplifying" it.
--
-- With BigQuery ML's default line-search starting rate (0.1), we have
-- watched this exact training configuration stop after ONE iteration,
-- report success, and produce a near-random model. The mechanics: the
-- first iteration makes under 1% progress on the loss, the early-stop
-- heuristic reads that as convergence, and training halts with a loss of
-- about 0.69 - which is ln(2), the log loss of a coin flip, i.e. the model
-- learned essentially nothing. Nothing errors. The model "trains", deploys,
-- and mis-ranks your entire list. On our data the same configuration with
-- ls_init_learn_rate = 1.0 cleared the early-stop threshold on the first
-- iteration and converged normally in about 6 iterations.
--
-- Two consequences for you:
--   1. Keep ls_init_learn_rate = 1.0 unless you have verified an
--      alternative converges on YOUR data.
--   2. Never trust a fit without checking ML.TRAINING_INFO shows more than
--      1 iteration and a final loss well below the ~0.69 null bound.
--      sql/evaluate_gates.sql performs both checks; a one-iteration fit
--      must fail your promotion gate no matter what else looks healthy.
-- ===========================================================================

CREATE OR REPLACE MODEL soop_model
OPTIONS (
  model_type = 'LOGISTIC_REG',
  auto_class_weights = TRUE,
  input_label_cols = ['unsubscribed_in_30d'],
  data_split_method = 'CUSTOM',
  data_split_col = 'is_eval_split',
  max_iterations = 20,
  l2_reg = 0.1,
  enable_global_explain = TRUE,
  ls_init_learn_rate = 1.0
) AS
SELECT
  -- Everything except the identifiers is a model input: the 23 features,
  -- the label (named in input_label_cols), and the split column (named in
  -- data_split_col, used for the eval split and excluded from features).
  * EXCEPT (subscriber_id, snapshot_date)
FROM soop_training_data;
