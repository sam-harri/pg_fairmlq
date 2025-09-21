\set ECHO none
\set QUIET 1
\pset format unaligned
\pset tuples_only true
\set ON_ERROR_STOP true

BEGIN;
SELECT plan(4);

-- ------------------------------------------------------------------
-- testing that job status flags are properly updated on pop/ack events

-- ------------------------------------------------------------------
-- testing flow 1 of jobs : submitted -> assigned -> failed

SELECT (public.mlq_submit(7::bigint, 5::smallint, 0::smallint, '{}'::jsonb)).id;

-- pop -> should become assigned
SELECT results_eq(
  $$SELECT (public.mlq_pop(2001::bigint)).status::text$$,
  $$VALUES ('assigned')$$,
  'after pop, job #1 is assigned'
);

-- ack false -> failed
SELECT public.mlq_ack((SELECT max(id) FROM public.mlq_job), false);
SELECT results_eq(
  $$SELECT status::text FROM public.mlq_job WHERE id = (SELECT max(id) FROM public.mlq_job)$$,
  $$VALUES ('failed')$$,
  'after ack(false), job #1 is failed'
);

-- ------------------------------------------------------------------
-- testing flow 2 of jobs : submitted -> assigned -> completed
SELECT (public.mlq_submit(7::bigint, 5::smallint, 0::smallint, '{}'::jsonb)).id;

-- pop -> assigned
SELECT results_eq(
  $$SELECT (public.mlq_pop(2002::bigint)).status::text$$,
  $$VALUES ('assigned')$$,
  'after pop, job #2 is assigned'
);

-- ack true -> completed
SELECT public.mlq_ack((SELECT max(id) FROM public.mlq_job), true);
SELECT results_eq(
  $$SELECT status::text FROM public.mlq_job WHERE id = (SELECT max(id) FROM public.mlq_job)$$,
  $$VALUES ('completed')$$,
  'after ack(true), job #2 is completed'
);

SELECT * FROM finish();
ROLLBACK;
