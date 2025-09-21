FROM postgres:17
RUN apt-get update && apt-get install -y \
    make git postgresql-server-dev-17 \
    postgresql-17-pgtap pgtap \
    && rm -rf /var/lib/apt/lists/*
RUN mkdir "/pg_fairmlq"
WORKDIR "/pg_fairmlq"
COPY . .
RUN make && make install