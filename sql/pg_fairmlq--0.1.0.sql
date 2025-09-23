\echo Use "CREATE EXTENSION pg_fairmlq" to load this file. \quit

CREATE TYPE  @extschema@.job_status AS ENUM ('submitted','assigned','completed', 'failed');

CREATE TABLE @extschema@.mlq_job (
  id bigint PRIMARY KEY GENERATED ALWAYS AS IDENTITY,
  tenant_id bigint NOT NULL,
  global_priority   smallint NOT NULL CHECK (global_priority BETWEEN 0 AND 10),
  tenant_job_priority smallint NOT NULL CHECK (tenant_job_priority BETWEEN 0 AND 10),
  payload jsonb NOT NULL,
  status @extschema@.job_status NOT NULL DEFAULT 'submitted',
  submitted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  assigned_at timestamptz,
  completed_at timestamptz,
  -- incase the worker fails before acking the job, the new worker can pick up the job that was
  -- assigned but never completed
  worker_id bigint
);
-- for finding highest global priority bucket with a job waiting to be picked up
CREATE INDEX mlq_ready_by_priority ON @extschema@.mlq_job (global_priority DESC) WHERE status = 'submitted';
-- for final selection of a job in pop() after knowing which global priority and tenent to chose from
CREATE INDEX mlq_pick_idx
  ON @extschema@.mlq_job (global_priority, tenant_id, tenant_job_priority DESC, submitted_at, id)
  WHERE status = 'submitted';
-- only useful for operational queries, like how many/what jobs does tenant X have, but you said that was a use case you needed
CREATE INDEX mlq_submitted_tenant ON @extschema@.mlq_job (tenant_id) WHERE status = 'submitted';

CREATE TABLE @extschema@.mlq_last_pop (
  global_priority smallint NOT NULL CHECK (global_priority BETWEEN 0 AND 10),
  tenant_id bigint NOT NULL,
  last_popped_at timestamptz NOT NULL,
  PRIMARY KEY (global_priority, tenant_id)
);

CREATE OR REPLACE FUNCTION @extschema@.mlq_pop(
  p_worker_id bigint
) RETURNS @extschema@.mlq_job
LANGUAGE plpgsql
SET search_path = @extschema@, pg_catalog
AS $$
DECLARE
  v_priority smallint;
  v_tenant   bigint;
  v_job      @extschema@.mlq_job;
BEGIN
  IF p_worker_id IS NULL THEN
    RAISE EXCEPTION 'p_worker_id must not be null';
  END IF;

  -- first we choose the highest priority bucket with work
  SELECT j.global_priority
    INTO v_priority
    FROM @extschema@.mlq_job j
   WHERE j.status = 'submitted'
   ORDER BY j.global_priority DESC
   LIMIT 1;

  -- case where there are no job in the queue for any priority
  IF v_priority IS NULL THEN
    RETURN NULL;
  END IF;

  -- now we choose which tenant in that bucket gets their job picked up
  -- using tenant LRU within that priority
  WITH tenants_with_work AS (
    SELECT
      j.tenant_id,
      MIN(j.submitted_at) AS oldest_submitted_at
    FROM @extschema@.mlq_job j
    WHERE j.status = 'submitted'
      AND j.global_priority = v_priority
    GROUP BY j.tenant_id
  ),
  lru AS (
    SELECT
      t.tenant_id,
      t.oldest_submitted_at,
        -- LRU key. if last pop is older thanthe  window (or NULL since 
        -- maybe it's their first ever job), then treat as not seen recently
        CASE
          WHEN lp.last_popped_at IS NULL THEN to_timestamp(0) -- no history
          WHEN lp.last_popped_at < clock_timestamp() - interval '1 hour' THEN to_timestamp(0) -- last LRU outside window
          ELSE lp.last_popped_at
        END AS effective_lru
      FROM tenants_with_work t
      LEFT JOIN @extschema@.mlq_last_pop lp
        ON lp.global_priority = v_priority AND lp.tenant_id = t.tenant_id
  )
  SELECT tenant_id
  INTO v_tenant
  FROM lru
  ORDER BY
    effective_lru ASC, -- prefer tenent served last
    CASE -- tie break when 2 tenents with no history (or history outside window)
      WHEN effective_lru = to_timestamp(0) THEN oldest_submitted_at
      ELSE NULL
    END ASC NULLS LAST,
    tenant_id ASC -- final stable tie-break
  LIMIT 1;

  -- now choose one job from that tenant+priority and lock it
  -- choose from available tenant job by tenant_job_priority DESC,
  -- and if equal then go by submitted_at ASC (FIFO)
  SELECT *
    INTO v_job
    FROM @extschema@.mlq_job
   WHERE status = 'submitted'
     AND global_priority = v_priority
     AND tenant_id = v_tenant
   ORDER BY tenant_job_priority DESC, submitted_at ASC, id ASC
   FOR UPDATE SKIP LOCKED
   LIMIT 1;

  -- case for race condition where say 2 workers query for a job at the same time, but the highest
  -- global priority contains only 1 job. Then one query would lock the row
  -- and claim the job, but the other would still be stuck in the global priority bucket 
  -- without another job to pick up
  -- in this case recurse to find a new job
  -- maybe should be a loop with X retries, idk tbh
  IF NOT FOUND THEN
    RETURN @extschema@.mlq_pop(p_worker_id);
  END IF;

  -- claimed job and mark as assigned
  UPDATE @extschema@.mlq_job
     SET status   = 'assigned',
         assigned_at = clock_timestamp(),
         worker_id = p_worker_id 
   WHERE id = v_job.id
   RETURNING * INTO v_job;

  -- update the tenant LRU table
  INSERT INTO @extschema@.mlq_last_pop AS lp (global_priority, tenant_id, last_popped_at)
  VALUES (v_priority, v_tenant, clock_timestamp())
  ON CONFLICT (global_priority, tenant_id)
  DO UPDATE SET last_popped_at = EXCLUDED.last_popped_at;

  RETURN v_job;
END;
$$ VOLATILE;

CREATE OR REPLACE FUNCTION @extschema@.mlq_ack(p_job_id bigint, p_ok boolean)
RETURNS void
LANGUAGE sql
SET search_path = @extschema@, pg_catalog
AS $$
  UPDATE @extschema@.mlq_job
     SET status =
      CASE WHEN p_ok
        THEN 'completed'::@extschema@.job_status
        ELSE 'failed'::@extschema@.job_status
      END
   WHERE id = p_job_id;
$$ VOLATILE;

CREATE OR REPLACE FUNCTION @extschema@.mlq_submit(
  p_tenant_id bigint,
  p_global_priority smallint,
  p_tenant_job_priority smallint,
  p_payload jsonb
) RETURNS @extschema@.mlq_job
LANGUAGE sql
SET search_path = @extschema@, pg_catalog
AS $$
  INSERT INTO @extschema@.mlq_job (tenant_id, global_priority, tenant_job_priority, payload)
  VALUES (p_tenant_id, p_global_priority, p_tenant_job_priority, p_payload)
  RETURNING *;
$$;
