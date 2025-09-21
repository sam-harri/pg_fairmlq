# pg_fairmlq

A pure PL/pgSQL, deterministic multi-level fair priority queue for multi-tenant apps.
Workers always pull from the highest global priority with work, then within that bucket we enforce per-tenant fairness via an LRU policy so no tenant hogs the runners.

How it works (TL;DR) :
- Pick the bucket with the highest global_priority that has jobs
- Pick a tenant (fairly) among tenants with jobs in that bucket, choose the one least recently served within a look-back window.
  - If a tenant has no history or hasn’t been served within the window, they’re treated as first in line
  - In the case where multiple tenants are first, choose the job that has been waiting the longest
  - If thats a tie then we do ASC on the tenant id to keep things deterministic instead of randomly picking
- Once the tenant has been chosen, we choose a job from that tenant in that global priority bucket ordered by the tenant's priority value (so that they can choose to prioritize jobs within the same global priority)
  - If thats a tie then we choose the older job, then if thats a tie again then we go by job_id ASC
- For race safety lock the row with FOR UPDATE SKIP LOCKED, mark it assigned with the worker_id, and update the LRU table. If a race empties the bucket mid-flight, we recurse to find the next job. (like the case where 2 queries race into a bucket with only 1 job)

## Ideas to change

- More of a TODO, but adding support for multiple queues (like a queue per job type for your different sized runners)
- To avoid starvation of lower priority jobs, I could implement a time-based priority growth scheme
- JSONB bulk insert function
- Timeout for when to turn jobs from assigned to failed, and function to make retreiving failed jobs easier
- Periodic cleaning using a cron job + online vacuum

## Dependencies

The tests require the pgtap extension to run.

## Install

You will require sudo privileges and the postgres development
libraries for your operating system in most cases.  For ubuntu on
postgres 16 for example, you can install them with:

```bash
sudo apt-get update && sudo apt-get install postgresql-server-dev-16 postgresql-16
```

Clone the repository and build and install the extension:

```bash
sudo make PG_CONFIG=$(which pg_config) install
```

This creates a new extension that can be installed with `CREATE
EXTENSION pg_fairmlq;'

Check to see the file landed:

```bash
ls $(pg_config --sharedir)/extension | grep pg_fairmlq
```

To then test it locally, start postgres server:

```bash
sudo systemctl enable --now postgresql
```

Then create the extension, and confirm it's installed:

```bash
sudo -u postgres psql -d postgres -c "CREATE EXTENSION pg_fairmlq;"
sudo -u postgres psql -d postgres -c "\dx+ pg_fairmlq"
```

Then can play around with the extension:

```
sudo -u postgres psql -d postgres
postgres=# \df *mlq*;
postgres=# \pset pager off
postgres=# SELECT (mlq_submit(42::bigint, 5::smallint, 0::smallint, '{}'::jsonb)).*;
postgres=# SELECT (mlq_pop(1001::bigint)).*;
postgres=# SELECT (mlq_ack(1::bigint, true));
```

To run the tests use the docker based test runner by running
'./test.sh'. This will require you have docker installed.

## API Overview / Usage

Enqueue a job :

```sql
SELECT mlq_submit(
  tenant_id: bigint,
  global_priority: smallint,
  tenant_job_priority: smallint,
  payload: jsonb
);
```

Dequeue a job :

```sql
SELECT mlq_pop(worker_id: bigint);
```

Ack a job (or mark as failed) :

```sql
SELECT mlq_ack(job_id: bigint, ok: boolean);
```