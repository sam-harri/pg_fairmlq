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
-- Testing things related to the global priority, like pop order and
-- failing on values outside the expected range

-- ------------------------------------------------------------------
-- Testing priority ordering, higher global_priority should pop first

SELECT (public.mlq_submit(42::bigint, 5::smallint, 0::smallint,  '{}'::jsonb)).id;
SELECT (public.mlq_submit(42::bigint, 10::smallint, 0::smallint, '{}'::jsonb)).id;
SELECT (public.mlq_submit(42::bigint, 1::smallint, 0::smallint, '{}'::jsonb)).id;

SELECT results_eq(
  $$SELECT (public.mlq_pop(2001::bigint)).id$$,
  $$SELECT id FROM public.mlq_job WHERE tenant_id = 42 AND global_priority = 10$$,
  'first pop selects highest global_priority (10)'
);

SELECT results_eq(
  $$SELECT (public.mlq_pop(2001::bigint)).id$$,
  $$SELECT id FROM public.mlq_job WHERE tenant_id = 42 AND global_priority = 5$$,
  'second pop selects second highest global_priority (5)'
);

SELECT results_eq(
  $$SELECT (public.mlq_pop(2001::bigint)).id$$,
  $$SELECT id FROM public.mlq_job WHERE tenant_id = 42 AND global_priority = 1$$,
  'last pop selects lowest global_priority (1)'
);

-- ------------------------------------------------------------------
-- Testing that you can't submit jobs outside the expected priority range

-- below range
SELECT throws_like(
  $$SELECT public.mlq_submit(99::bigint, -1::smallint, 0::smallint, '{}'::jsonb)$$,
  '%global_priority_check%',
  'rejects global_priority < 0 (message LIKE)'
);

-- above range
SELECT throws_like(
  $$SELECT public.mlq_submit(99::bigint, 11::smallint, 0::smallint, '{}'::jsonb)$$,
  '%global_priority_check%',
  'rejects global_priority > 10 (message LIKE)'
);

SELECT * FROM finish();
ROLLBACK;
