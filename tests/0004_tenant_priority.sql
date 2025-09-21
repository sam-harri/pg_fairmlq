\set ECHO none
\set QUIET 1

\pset format unaligned
\pset tuples_only true
\pset pager

\set ON_ERROR_ROLLBACK 1
\set ON_ERROR_STOP true
\set QUIET 1

BEGIN;
SELECT plan(5);

-- ------------------------------------------------------------------
-- Testing things related to the tenant_job_priority, like pop order and
-- failing on values outside the expected range

-- ------------------------------------------------------------------
-- Testing ordering within a global_priority bucket, higher tenant_job_priority 
-- should pop first (same tenant + same global_priority)

SELECT (public.mlq_submit(77::bigint, 5::smallint, 1::smallint, '{}'::jsonb)).id;
SELECT (public.mlq_submit(77::bigint, 5::smallint, 7::smallint, '{}'::jsonb)).id;
SELECT (public.mlq_submit(77::bigint, 5::smallint, 3::smallint, '{}'::jsonb)).id;

SELECT results_eq(
  $$SELECT (public.mlq_pop(3001::bigint)).id$$,
  $$SELECT id FROM public.mlq_job
      WHERE tenant_id = 77 AND global_priority = 5 AND tenant_job_priority = 7$$,
  'first pop selects highest tenant_job_priority (7)'
);

SELECT results_eq(
  $$SELECT (public.mlq_pop(3001::bigint)).id$$,
  $$SELECT id FROM public.mlq_job
      WHERE tenant_id = 77 AND global_priority = 5 AND tenant_job_priority = 3$$,
  'second pop selects next tenant_job_priority (3)'
);

SELECT results_eq(
  $$SELECT (public.mlq_pop(3001::bigint)).id$$,
  $$SELECT id FROM public.mlq_job
      WHERE tenant_id = 77 AND global_priority = 5 AND tenant_job_priority = 1$$,
  'last pop selects lowest tenant_job_priority (1)'
);

-- ------------------------------------------------------------------
-- Testing that you can't submit jobs outside the expected tenant_job_priority range

-- below range
SELECT throws_like(
  $$SELECT public.mlq_submit(88::bigint, 5::smallint, -1::smallint, '{}'::jsonb)$$,
  '%tenant_job_priority_check%',
  'rejects tenant_job_priority < 0'
);

-- above range
SELECT throws_like(
  $$SELECT public.mlq_submit(88::bigint, 5::smallint, 11::smallint, '{}'::jsonb)$$,
  '%tenant_job_priority_check%',
  'rejects tenant_job_priority > 10'
);

SELECT * FROM finish();
ROLLBACK;
