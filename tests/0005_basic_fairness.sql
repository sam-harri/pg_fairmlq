\set ECHO none
\set QUIET 1

\pset format unaligned
\pset tuples_only true
\pset pager

\set ON_ERROR_ROLLBACK 1
\set ON_ERROR_STOP true
\set QUIET 1

BEGIN;
SELECT plan(1);

-- ------------------------------------------------------------------
-- Fairness across tenants within the same global_priority bucket.
-- Setup is three tenants, with 10, 100, and 1 jobs (inserted in that order).
-- Because we have fairness first (but theyre all new), followed by inserted_at, we expect the 
-- tenant with 10 jobs to be picked up first, then the one with 100 jobs, then the one
-- with 1. After that it should alternate between the tenant with 10 and 100 jobs in the queue

SELECT (public.mlq_submit(100::bigint, 10::smallint, 0::smallint, '{}'::jsonb)).id
FROM generate_series(1,10);

SELECT (public.mlq_submit(200::bigint, 10::smallint, 0::smallint, '{}'::jsonb)).id
FROM generate_series(1,100);

SELECT (public.mlq_submit(300::bigint, 10::smallint, 0::smallint, '{}'::jsonb)).id;

SELECT results_eq(
  $$
  SELECT tenant_id FROM (VALUES
    ((public.mlq_pop(9001::bigint)).tenant_id),
    ((public.mlq_pop(9002::bigint)).tenant_id),
    ((public.mlq_pop(9003::bigint)).tenant_id),
    ((public.mlq_pop(9004::bigint)).tenant_id),
    ((public.mlq_pop(9001::bigint)).tenant_id),
    ((public.mlq_pop(9002::bigint)).tenant_id),
    ((public.mlq_pop(9003::bigint)).tenant_id),
    ((public.mlq_pop(9004::bigint)).tenant_id)
  ) AS pops(tenant_id)
  $$,
  $$VALUES (100::bigint),(200::bigint),(300::bigint),(100::bigint),(200::bigint),(100::bigint),(200::bigint), (100::bigint)$$,
  'LRU fairness sequence across tenants within priority=10'
);

SELECT * FROM finish();
ROLLBACK;
