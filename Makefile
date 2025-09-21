EXTENSION = pg_fairmlq
DATA = sql/pg_fairmlq--0.1.0.sql

PG_CONFIG = pg_config
PGXS := $(shell $(PG_CONFIG) --pgxs)
include $(PGXS)
