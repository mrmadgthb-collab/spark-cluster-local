# Local Spark Lakehouse Stack

A docker-compose driven analytics playground that wires together Hadoop, Hive, Spark, Trino, Kafka, MongoDB, MinIO, and a custom Jupyter Lab so you can prototype data-lake/lakehouse workloads from a single machine.

## Architecture at a Glance

| Service | Image | Purpose |
| --- | --- | --- |
| Zookeeper / Kafka | confluentinc/cp-zookeeper, confluentinc/cp-kafka | Event backbone for streaming scenarios |
| Hadoop NameNode / DataNode | bde2020/hadoop-* | HDFS storage backing Hive and Spark |
| Hive Metastore + PostgreSQL | bde2020/hive:2.3.2-postgresql-metastore + postgres:15 | Central catalog, auto-initialised via `schematool` |
| HiveServer2 | bde2020/hive:2.3.2 | JDBC/Thrift SQL endpoint |
| Spark Master / Worker / History | bde2020/spark-* | Compute engine configured for Hive + MinIO + Delta |
| MongoDB | mongo:7.0 | Document store usable directly or via Trino |
| MinIO (+ mc init job) | minio/minio + minio/mc | S3-compatible object storage with `lakehouse` bucket pre-created |
| Trino | trinodb/trino:432 | SQL query engine exposing Hive, Mongo, and Delta catalogs |
| Jupyter Lab | custom build | Python 3.11 + PySpark 3.3.0 notebooks with password auth (`pass123`) |

### What’s Working

- `docker compose up -d` brings every service up with health checks (see `docker compose ps`).
- Jupyter Lab (http://localhost:8888, password `pass123`) can reach the remote Spark master and Hive metastore—`SHOW DATABASES` succeeds and Hive tables are queryable.
- Hive metastore is backed by PostgreSQL with md5 auth and bootstrapped schema; Hadoop NN/DN and Spark history directories are prepped automatically.
- MinIO is healthy, exposes the web console on http://localhost:9006, and contains the `lakehouse` bucket that Spark/Hive/Trino can target.
- Trino comes up healthy with Hive, Mongo, and Delta catalogs mounted (Mongo uses the modern `connection-url` instead of deprecated seeds).

### Known Gap

Spark (via notebooks) currently fails when writing Delta tables to MinIO with:

```
java.io.IOException: From option fs.s3a.aws.credentials.provider java.lang.ClassNotFoundException: Class org.apache.hadoop.fs.s3a.auth.IAMInstanceCredentialsProvider not found
```

The AWS/S3A jars are downloaded (3.3.6), but Spark is still attempting to load the legacy provider. Clearing the `/home/jovyan/.ivy2` cache inside the Jupyter container or explicitly forcing the provider list in your Spark session should resolve this when you revisit it. Until then, treat the MinIO write/read portion of the smoke test as **expected to fail** even though the rest of the stack is healthy.

## Getting Started

### 1. Prerequisites

- Docker Engine + Compose Plugin
- ~8 GB of RAM and 4+ vCPUs recommended

### 2. Build the Jupyter image

```
docker compose build jupyter
```

### 3. Launch the stack

```
docker compose up -d
```

The first run downloads a lot of images; expect a few minutes.

### 4. Check service health

```
docker compose ps
```

All services should show `Up` (many have `healthy` states). If a container exits, inspect logs:

```
docker compose logs <service> --tail 200
```

### 5. Access endpoints

| Component | URL / Port | Credentials |
| --- | --- | --- |
| Jupyter Lab | http://localhost:8888 | Password `pass123` (token disabled) |
| MinIO API / Console | http://localhost:9005 / http://localhost:9006 | `minioadmin` / `minioadmin` |
| Spark Master UI | http://localhost:8080 | — |
| Spark History UI | http://localhost:18080 | — |
| Hadoop NN UI | http://localhost:9870 | — |
| HiveServer2 JDBC | `jdbc:hive2://localhost:10000/default` | hive / hive |
| Trino CLI/UI | http://localhost:8088 | No auth |
| Kafka Bootstrap | `kafka:9092` inside network | — |
| MongoDB | `mongodb://localhost:27017` | — |

## Sample Notebook Workflow

1. Place your notebooks under `notebooks/` (already volume-mounted to `/home/jovyan/work`).
2. Browse to http://localhost:8888, enter `pass123`, and open or create a Python 3 notebook.
3. Use the following cell to bootstrap Spark + Hive access:

```python
from pyspark.sql import SparkSession

spark = (SparkSession.builder
         .master("spark://spark-master:7077")
         .appName("NotebookSession")
         .config("spark.hadoop.hive.metastore.uris", "thrift://hive-metastore:9083")
         .enableHiveSupport()
         .getOrCreate())

spark.sql("SHOW DATABASES").show()
```

4. To read/write Delta data on MinIO, use (replace bucket/path as needed):

```python
bucket = "lakehouse"
path = f"s3a://{bucket}/demo_delta"

spark.range(10).write.format("delta").mode("overwrite").save(path)

df = spark.read.format("delta").load(path)
df.show()
```

> **Heads-up:** The write step currently fails with the S3A provider error noted above. Once you clear the cached Ivy jars or adjust the provider config, rerun the cell to verify MinIO access.

5. When finished, stop the cluster:

```
docker compose down
```

(Use `docker compose down -v` to remove volumes like the metastore database.)

## Tips & Troubleshooting

- **Hive metastore restarts instantly** – ensure the Postgres container is still running (`docker compose ps`) and that port 55432 on the host isn’t occupied.
- **Jupyter says unhealthy** – the new healthcheck simply curls `http://localhost:8888/lab` inside the container. During the first few seconds of startup it returns 000; Compose recreates the container once more to settle it.
- **MinIO bucket missing** – rerun the helper job: `docker compose up -d minio-init`.
- **Spark event-log permission denied** – handled automatically by `spark-history-init`, but if you ever purge volumes manually, rerun that helper so `/spark/history` is world-writable.
- **S3A credential provider error** – remove `/home/jovyan/.ivy2` inside the Jupyter container (`docker compose exec jupyter rm -rf /home/jovyan/.ivy2`) to force PySpark to pull the upgraded Hadoop jars, or explicitly set `spark._jsc.hadoopConfiguration().set("fs.s3a.aws.credentials.provider", "org.apache.hadoop.fs.s3a.SimpleAWSCredentialsProvider")` before writing.

Happy prototyping!
