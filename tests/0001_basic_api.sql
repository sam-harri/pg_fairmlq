\set ECHO none
\set QUIET 1
\pset format unaligned
\pset tuples_only true
\set ON_ERROR_STOP true

CREATE EXTENSION IF NOT EXISTS pgtap;
CREATE EXTENSION IF NOT EXISTS pg_fairmlq;

BEGIN;
SELECT plan(3);

-- ------------------------------------------------------------------
-- testing the most basic API functionality. If this test fails you
-- really messed something up >:(

-- ------------------------------------------------------------------
-- Submitting, popping, and acking a job

SELECT lives_ok(
  $$SELECT (public.mlq_submit(42::bigint, 0::smallint, 0::smallint, '{}'::jsonb))$$,
  'submit executes without error'
);

SELECT lives_ok(
  $$SELECT (public.mlq_pop(1001::bigint)).id$$,
  'pop executes without error'
);

SELECT lives_ok(
  $$SELECT public.mlq_ack((SELECT max(id) FROM public.mlq_job), true)$$,
  'ack executes without error'
);

SELECT * FROM finish();
ROLLBACK;
