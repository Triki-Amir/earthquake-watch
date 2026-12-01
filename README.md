# Earthquake Watch: how the CloudFormation (YAML) files work

This document explains the three YAML files of the project line by line:

| File | What it creates | Slides |
|---|---|---|
| `1-pipeline.yaml` | The data pipeline: S3 bucket, Firehose, 2 Lambdas, schedule, Glue tables, Athena | 5 to 10 |
| `2-notebook.yaml` | The SageMaker notebook used to train the ML model | 11 to 12 |
| `3-webapp.yaml` | The EC2 server that runs the Streamlit web app (dashboard, ML, AI assistant) | 13 to 14 |

Part 1 explains the idea behind these files (Infrastructure as Code with CloudFormation), and Part 2 explains each file. Part 3 shows how the three files depend on each other, and Part 4 lists the traps worth knowing before the final presentation.

---

## Part 1: The principle (Infrastructure as Code)

### 1.1 What "Infrastructure as Code" (IaC) means

There are two ways to build something on AWS:

1. **By hand**: you open the console and click "Create bucket", "Create function", and so on. It works, but nobody can repeat it exactly, and you forget what you clicked.
2. **As code (IaC)**: you write a text file that **describes** everything you want (a bucket with this name, a Lambda with this code, a server of this size). A tool reads the file and builds everything for you.

On AWS, that tool is **CloudFormation**, and the text file is a **template** written in YAML (or JSON).

**Declarative, not step by step.** A template is not a script with "do this, then that". It is a **description of the final result**. You say *what* you want, and CloudFormation decides *how* and *in which order* to create it.

### 1.2 Template, stack, and resource

| Word | Meaning | In our project |
|---|---|---|
| **Template** | The YAML file (the plan) | `1-pipeline.yaml` |
| **Stack** | What you get when you upload a template: the group of real AWS things built from it | The stack you named, e.g. `quake-pipeline` |
| **Resource** | One AWS thing inside the stack | The S3 bucket, a Lambda, a Glue table... |

What happens when you click **Create stack**:

```
 You upload           CloudFormation reads it,           Real resources
 the template   --->  works out the order, then   --->  exist in your
 (YAML)               calls the AWS APIs for you          account
                            |
                            +--> if ONE resource fails, it deletes everything it
                                 created (ROLLBACK). You never get a half-built stack.
```

The stack status tells you where it is:
- `CREATE_IN_PROGRESS`: still building
- `CREATE_COMPLETE`: everything was built (this is what slide 7 shows)
- `ROLLBACK_COMPLETE`: something failed, everything was removed. Open the **Events** tab to see which resource failed and why.

Three more actions matter:
- **Update stack**: you change the template or a parameter, and CloudFormation changes only what is different.
- **Delete stack**: CloudFormation deletes every resource it created. This is how you clean up at the end of the project.
- The same template can be deployed again in another account. This is how you moved to your teammate's lab when one account was blocked (slide 15).

### 1.3 How CloudFormation knows the order

Some resources need others first: the Lambda needs the Firehose stream to exist, and Firehose needs the bucket. You never write the order yourself. CloudFormation reads the **references** between resources (`!Ref`, `!GetAtt`, `!Sub`, explained below) and builds a dependency graph:

```
DataBucket ──> DeliveryStream ──> IngestionFunction ──> ScheduleRule ──> SchedulePermission
    │
    ├──> BackfillFunction
    ├──> RawTable / HistoryTable (they also need GlueDatabase)
    └──> AthenaWorkGroup ──> the 4 saved queries
```

Resources that do not depend on each other are created **at the same time**. When the dependency is not visible in a reference, you add `DependsOn:` by hand (used for the log groups, see 2.1.4).

### 1.4 The five sections of a template

Every one of our files has the same shape:

```yaml
AWSTemplateFormatVersion: "2010-09-09"   # Always this value. It is the version of the template language, not a date you choose.
Description: ...                          # Free text shown in the console.

Parameters:    # Values asked when you create the stack (form fields in the console).
Resources:     # THE IMPORTANT PART: what to create. The only section that is required.
Outputs:       # Values shown at the end in the "Outputs" tab (bucket name, web address...).
```

Each resource has the same structure:

```yaml
Resources:
  DataBucket:                 # Logical name: a name used INSIDE the template only.
    Type: AWS::S3::Bucket     # What kind of AWS thing it is (format: AWS::Service::Thing).
    Properties:               # Its settings. Each Type has its own list of properties.
      BucketName: ...
```

The **logical name** (`DataBucket`) is only a label inside the file. The **real name** in AWS is set by a property (`BucketName`, `FunctionName`...). If you do not give a real name, CloudFormation invents one such as `quake-pipeline-DataBucket-1A2B3C`.

### 1.5 The special functions (`!Ref`, `!GetAtt`, `!Sub`...)

YAML alone is just text. These functions, called **intrinsic functions**, make the values dynamic:

| Function | What it does | Example in our files | Result |
|---|---|---|---|
| `!Ref X` | For a **parameter**: its value. For a **resource**: its main identifier (usually the name or ID). | `!Ref DataBucket` | `quake-data-992382501121-us-east-1` |
| `!GetAtt X.Attr` | Gets another attribute of a resource | `!GetAtt DataBucket.Arn` | `arn:aws:s3:::quake-data-...` |
| `!Sub "text ${X}"` | Builds a text by replacing each `${...}` | `!Sub "s3://${DataBucket}/raw/"` | `s3://quake-data-.../raw/` |
| `Fn::Base64` | Encodes text in Base64 (EC2 needs user data in that format) | in `3-webapp.yaml` | |

What `!Ref` returns depends on the type: for a bucket it is the bucket name, for a Lambda the function name, for an EC2 instance the instance ID (`i-0abc...`).

**Pseudo parameters** are values that AWS fills in for you, without asking:

| Pseudo parameter | Value |
|---|---|
| `${AWS::AccountId}` | Your 12-digit account number |
| `${AWS::Region}` | The region where you deploy (`us-east-1`) |
| `${AWS::StackName}` | The name you gave to the stack |

This is how the bucket gets a name that is **unique in the world** (S3 requires it) without anyone typing it: `quake-data-${AWS::AccountId}-${AWS::Region}`.

An **ARN** (Amazon Resource Name) is the full address of any AWS thing, for example `arn:aws:iam::992382501121:role/LabRole`. Services use ARNs to point at each other.

### 1.6 Why every file uses `LabRole` (AWS Academy)

Each AWS service needs **permissions** to talk to other services: the Lambda must be allowed to write to Firehose, Firehose must be allowed to write to S3, and so on. In AWS, permissions are given through an **IAM role**, which is a set of permissions that a service "puts on" when it works.

In AWS Academy Learner Lab you **cannot create IAM roles**. The lab gives you one ready-made role called `LabRole`, with broad permissions. So every template:
- has a parameter `LabRoleName` (default `LabRole`), and
- builds its ARN: `!Sub "arn:aws:iam::${AWS::AccountId}:role/${LabRoleName}"`.

Because the templates create no IAM resources, you never need to tick the "I acknowledge that CloudFormation might create IAM resources" box. In a real company, you would create one small role per service with only the permissions it needs (the "least privilege" principle).

### 1.7 The AWS services used, in one sentence each

| Service | Role in the project |
|---|---|
| **S3** | File storage. Our "data lake": one bucket with folders `raw/`, `history/`, `models/`, `app/`, `athena-results/` |
| **Lambda** | Runs a small Python function without a server. You pay only while it runs. |
| **EventBridge** | The alarm clock: starts the ingestion Lambda every 5 minutes |
| **Kinesis Data Firehose** | A "conveyor belt": receives records, groups them, writes them to S3 as files |
| **CloudWatch Logs** | Keeps everything the Lambdas `print()` |
| **Glue Data Catalog** | A catalog that says "the files in this S3 folder form a table with these columns" |
| **Athena** | Runs SQL directly on the S3 files, using the Glue catalog |
| **SageMaker** | Hosted Jupyter notebook to train the ML model |
| **EC2** | A virtual server (Linux) that runs the web app 24/7 |
| **IAM** | Permissions (here, only the existing `LabRole` / `LabInstanceProfile`) |

---

## Part 2: The three templates, one by one

### 2.1 `1-pipeline.yaml`: the data pipeline

The whole data flow in one picture:

```
                every 5 min
 EventBridge ──────────────> Lambda "quake-ingestion" ──> Firehose "quake-stream" ──> S3  raw/
 (ScheduleRule)              reads USGS last hour          waits 60 s or 1 MB,
                                                           then writes one file
 You (Test button, once) ──> Lambda "quake-backfill" ────────────────────────────────> S3  history/
                             reads USGS 2015 -> today

 S3 raw/ + history/  <── Glue tables "raw" and "history" (they only DESCRIBE the files)
                     <── Athena reads them with SQL ──> view "quakes" ──> web app and AI agent
```

#### 2.1.1 Parameters

```yaml
Parameters:
  LabRoleName:
    Type: String
    Default: LabRole
```

A single parameter: the name of the IAM role to use (see 1.6). You can leave it as is.

#### 2.1.2 `DataBucket`: the S3 bucket

```yaml
DataBucket:
  Type: AWS::S3::Bucket
  Properties:
    BucketName: !Sub "quake-data-${AWS::AccountId}-${AWS::Region}"
    LifecycleConfiguration:
      Rules:
        - Id: delete-old-athena-results
          Status: Enabled
          Prefix: athena-results/
          ExpirationInDays: 7
        - Id: delete-firehose-errors
          Status: Enabled
          Prefix: errors/
          ExpirationInDays: 7
```

- **BucketName**: the account number makes the name unique worldwide, for example `quake-data-992382501121-us-east-1`. The two other templates **rebuild the same name** the same way, which is how they find the bucket (see Part 3).
- **LifecycleConfiguration**: automatic cleanup rules. S3 itself deletes files older than 7 days in `athena-results/` (every Athena query writes its result there) and `errors/` (records Firehose could not deliver). This stops the bucket from filling with useless files. The real data in `raw/` and `history/` is kept.

In S3 there are no real folders. `raw/` is just the start of the file name (a "prefix"), and the console displays it as a folder.

#### 2.1.3 `DeliveryStream`: Kinesis Data Firehose

```yaml
DeliveryStream:
  Type: AWS::KinesisFirehose::DeliveryStream
  Properties:
    DeliveryStreamName: quake-stream
    DeliveryStreamType: DirectPut
    ExtendedS3DestinationConfiguration:
      BucketARN: !GetAtt DataBucket.Arn
      RoleARN: !Sub "arn:aws:iam::${AWS::AccountId}:role/${LabRoleName}"
      Prefix: raw/
      ErrorOutputPrefix: errors/
      CompressionFormat: UNCOMPRESSED
      BufferingHints:
        IntervalInSeconds: 60
        SizeInMBs: 1
```

Firehose is a **buffer between the producer (Lambda) and storage (S3)**. Why not write directly from the Lambda to S3? Because Firehose groups many small records into one file, and it retries on its own if S3 fails. In a real system with thousands of events per second, writing one file per event would be slow and expensive.

| Property | Meaning |
|---|---|
| `DirectPut` | Producers send records directly to Firehose with the `PutRecord` / `PutRecordBatch` API. The other option reads from a Kinesis Data Stream, which we do not need. |
| `BucketARN` | Where to write. `!GetAtt` gives the ARN of our bucket, which also tells CloudFormation to create the bucket **first**. |
| `RoleARN` | Firehose "puts on" LabRole to get permission to write to S3 |
| `Prefix: raw/` | Files go to `raw/`. Firehose adds the date on its own, so a real path looks like `raw/2026/11/26/14/quake-stream-1-2026-11-26-14-05-12-abcd...` |
| `ErrorOutputPrefix: errors/` | Records that fail go here instead of being lost |
| `UNCOMPRESSED` | Plain text files, easy to open and read (gzip would be cheaper at large scale) |
| `BufferingHints` | Firehose writes a file **when 60 seconds have passed OR 1 MB is collected, whichever comes first**. 60 s is the minimum, so new data appears in S3 about one minute after the Lambda runs. |

#### 2.1.4 `IngestionLogGroup` + `IngestionFunction`: the real-time Lambda

```yaml
IngestionLogGroup:
  Type: AWS::Logs::LogGroup
  Properties:
    LogGroupName: /aws/lambda/quake-ingestion
    RetentionInDays: 7
```

Each Lambda writes its `print()` output to a CloudWatch log group named `/aws/lambda/<function name>`. If you do not create it, Lambda creates it automatically **with no expiry date**, and it stays in your account even after you delete the stack. Creating it in the template means the logs are deleted after 7 days, and the group is deleted along with the stack.

```yaml
IngestionFunction:
  Type: AWS::Lambda::Function
  DependsOn: IngestionLogGroup
  Properties:
    FunctionName: quake-ingestion
    Runtime: python3.12
    Handler: index.lambda_handler
    Timeout: 30
    MemorySize: 128
    Role: !Sub "arn:aws:iam::${AWS::AccountId}:role/${LabRoleName}"
    Environment:
      Variables:
        STREAM_NAME: !Ref DeliveryStream
    Code:
      ZipFile: |
        ...Python code...
```

| Property | Meaning |
|---|---|
| `DependsOn: IngestionLogGroup` | Forces the log group to be created **before** the function. Nothing in the properties points at the log group, so without this line CloudFormation would not know the order, and the Lambda could create the group first (with no expiry). |
| `Runtime: python3.12` | Language and version |
| `Handler: index.lambda_handler` | Where the code starts: file `index.py`, function `lambda_handler`. With inline code (`ZipFile`), CloudFormation always names the file `index.py`. |
| `Timeout: 30` | The function is stopped if it runs more than 30 seconds |
| `MemorySize: 128` | 128 MB of RAM, the smallest and cheapest size. Enough to download one small JSON file. |
| `Role` | LabRole, which gives permission to call Firehose |
| `Environment` | Variables the code reads with `os.environ[...]`. `!Ref DeliveryStream` gives the stream name `quake-stream`. The name is not written inside the Python code, so the code stays generic. |
| `Code: ZipFile: \|` | The Python code is written **inside the template**. The `\|` in YAML means "a block of text, keep the line breaks". This only works for small functions. Bigger ones are uploaded as a .zip in S3. |

**What the Python code does:**

```python
FEED = "https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/all_hour.geojson"
firehose = boto3.client("firehose")      # boto3 = the AWS library for Python, already installed in Lambda
```

1. `lambda_handler(event, context)` is called every 5 minutes. `event` is what EventBridge sends (not used here) and `context` holds runtime information (not used).
2. `urllib.request.urlopen(FEED)` downloads **all earthquakes of the last hour** from USGS, in GeoJSON format.
3. `to_row(f)` flattens each earthquake. In GeoJSON, the coordinates are in `geometry.coordinates = [longitude, latitude, depth]` and the rest is in `properties`. The function turns them into **one flat dictionary with the 14 fields** (slide 4).
4. `fmt(ms)` converts the USGS time (milliseconds since 1970) into readable text `2026-11-26 14:05:12` (UTC).
5. Each row becomes `json.dumps(row) + "\n"`: **one JSON object per line** (the "JSON Lines" format). The `\n` matters. Without it, Firehose would glue all the records on a single line and Athena could not separate them.
6. `put_record_batch` sends the records to Firehose in groups of at most **500** (the API limit per call). `FailedPutCount` counts the records that failed, so `sent` is the number really accepted.
7. `print(...)` writes to CloudWatch Logs. This is the "3 earthquakes sent to Firehose" message from slide 8.

**Duplicates are expected.** The Lambda runs every 5 minutes but reads the last **hour** each time, so the same earthquake is sent about 12 times. USGS also updates an earthquake after it happens (a better magnitude, for example). This is on purpose, so nothing is missed, and the Athena view removes the duplicates (see 2.1.8).

#### 2.1.5 `ScheduleRule` + `SchedulePermission`: the every-5-minutes trigger

```yaml
ScheduleRule:
  Type: AWS::Events::Rule
  Properties:
    Name: quake-every-5-minutes
    ScheduleExpression: rate(5 minutes)
    State: ENABLED
    Targets:
      - Id: ingestion-lambda
        Arn: !GetAtt IngestionFunction.Arn
```

An EventBridge rule is a timer. `rate(5 minutes)` means "every 5 minutes" (`cron(...)` expressions are also possible). `Targets` says what to start: our Lambda, found by its ARN.

```yaml
SchedulePermission:
  Type: AWS::Lambda::Permission
  Properties:
    FunctionName: !Ref IngestionFunction
    Action: lambda:InvokeFunction
    Principal: events.amazonaws.com
    SourceArn: !GetAtt ScheduleRule.Arn
```

The rule alone is **not enough**. A Lambda refuses to be called by anyone who is not allowed. This resource adds a permission **on the Lambda itself**: "the EventBridge service (`events.amazonaws.com`) may invoke (`lambda:InvokeFunction`) this function, but only from this rule (`SourceArn`)". Without it, the rule fires every 5 minutes and the Lambda never runs. This is a very common beginner mistake.

To pause ingestion (to save money, for example), set the rule to **Disabled** in the EventBridge console.

#### 2.1.6 `BackfillLogGroup` + `BackfillFunction`: the history, loaded once

Same structure as the ingestion Lambda, with these differences:

| | Ingestion | Backfill |
|---|---|---|
| Started by | EventBridge, every 5 min | **You, once**, with the **Test** button in the Lambda console |
| Data | Last hour, all magnitudes | Since 2015, magnitude 5+ only |
| Writes to | Firehose, then `raw/` | **Directly to S3** in `history/` |
| `Timeout` | 30 s | **900 s** (15 min, the maximum Lambda allows) |
| `MemorySize` | 128 MB | 512 MB (one year of data is held in memory) |

Environment variables: `BUCKET` (bucket name via `!Ref DataBucket`), `START_YEAR: "2015"`, `MIN_MAGNITUDE: "5"`. These are text in quotes because environment variables are always text. You can change them in the console without touching the code.

**What the code does:**
1. Loops over each year from 2015 to the current year.
2. For each year, calls the USGS search API: `starttime=2015-01-01&endtime=2016-01-01&minmagnitude=5`. One request per year keeps each answer under the USGS limit of 20,000 results per request.
3. Converts each earthquake with the **same `to_row`** as the ingestion Lambda, so `raw/` and `history/` have exactly the same columns.
4. Writes one file per year with `s3.put_object`: `history/quakes_2015.json`, `history/quakes_2016.json`... (12 files, 20,939 earthquakes, 6.6 MB, slide 9).

Firehose is not used here because the data comes in large blocks, not as a continuous stream. Writing one file per year directly is simpler. If you run it again, the files are **overwritten** (same name), not duplicated.

#### 2.1.7 `GlueDatabase`, `RawTable`, `HistoryTable`: the data catalog

This is the part that is hardest to understand at first. **Glue does not store any data.** It only stores a **description**: "the files in `s3://.../raw/` are a table called `raw`, each line is JSON, and these are the columns and their types." This is called **schema-on-read**: the files stay as they are, and the structure is applied only when someone reads them.

```yaml
GlueDatabase:
  Type: AWS::Glue::Database
  Properties:
    CatalogId: !Ref AWS::AccountId      # Each account has one catalog, identified by the account number
    DatabaseInput:
      Name: quakedb                     # A database is just a folder that groups tables
```

```yaml
RawTable:
  Type: AWS::Glue::Table
  Properties:
    CatalogId: !Ref AWS::AccountId
    DatabaseName: !Ref GlueDatabase
    TableInput:
      Name: raw
      TableType: EXTERNAL_TABLE
      Parameters:
        classification: json
      StorageDescriptor:
        Location: !Sub "s3://${DataBucket}/raw/"
        InputFormat: org.apache.hadoop.mapred.TextInputFormat
        OutputFormat: org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat
        SerdeInfo:
          SerializationLibrary: org.openx.data.jsonserde.JsonSerDe
          Parameters:
            ignore.malformed.json: "true"
        Columns:
          - { Name: id, Type: string }
          - { Name: magnitude, Type: double }
          ...
```

| Property | Meaning |
|---|---|
| `EXTERNAL_TABLE` | The data lives **outside** the database (in S3). Deleting the table never deletes the files. |
| `classification: json` | A label that says the data is JSON |
| `Location` | The S3 folder that holds the data. Athena reads **every file in it and in all subfolders**, which is why the Firehose date subfolders (`raw/2026/11/26/14/...`) are read too. |
| `InputFormat: TextInputFormat` | "Read the files as text, **one line = one record**". This is why the Lambdas add `\n` after each JSON. |
| `OutputFormat` | Required by the format (from Hadoop/Hive), but not used because we only read |
| `SerdeInfo` / `JsonSerDe` | A **SerDe** (Serializer/Deserializer) turns each line into columns. `JsonSerDe` reads a JSON line and matches each key to the column with the same name: `"magnitude": 5.4` goes into column `magnitude`. |
| `ignore.malformed.json: "true"` | If a line is broken, skip it instead of making the whole query fail |
| `Columns` | Names and types: `string` (text), `double` (decimal number), `int` (whole number). Names must match the keys written by `to_row`. |

`HistoryTable` is **identical**, with `Name: history` and `Location: s3://.../history/`.

`{ Name: id, Type: string }` is just a compact YAML way of writing a small dictionary on one line. It means the same as:
```yaml
- Name: id
  Type: string
```

`event_time` is stored as `string` (text) and turned into a real date in the view.

#### 2.1.8 `AthenaWorkGroup` and the 4 `NamedQuery`: SQL on S3

**Athena** is a SQL engine with no server to manage. You write `SELECT ...`, Athena asks Glue where the files are and what the columns are, reads the files from S3, and returns the result. You pay **for the amount of data read** (about $5 per terabyte).

```yaml
AthenaWorkGroup:
  Type: AWS::Athena::WorkGroup
  Properties:
    Name: quake-workgroup
    RecursiveDeleteOption: true
    State: ENABLED
    WorkGroupConfiguration:
      EnforceWorkGroupConfiguration: true
      BytesScannedCutoffPerQuery: 1073741824
      ResultConfiguration:
        OutputLocation: !Sub "s3://${DataBucket}/athena-results/"
```

A **workgroup** is a set of rules for queries.

| Property | Meaning |
|---|---|
| `BytesScannedCutoffPerQuery: 1073741824` | 1 GB (1024 x 1024 x 1024 bytes). A query that would read more is **cancelled**. This protects the lab budget, for example if the AI agent writes a bad query (slide 14). Our whole dataset is about 7 MB, so normal queries are far below the limit. |
| `OutputLocation` | Athena always saves each result as a CSV file in S3. Here it goes to `athena-results/`, which the lifecycle rule cleans after 7 days. |
| `EnforceWorkGroupConfiguration: true` | Users and apps cannot override these settings (they cannot remove the 1 GB cap) |
| `RecursiveDeleteOption: true` | When the stack is deleted, the workgroup is deleted even if it contains saved queries and history. Without it, stack deletion would fail. |

The web app uses this workgroup by name (`ATHENA_WORKGROUP=quake-workgroup` in `3-webapp.yaml`).

**The 4 `NamedQuery` resources** are **saved queries**. CloudFormation only **saves** them; it does **not run** them. You find them in the Athena console, in the **Saved queries** tab, and click **Run**.

**Query 1, "Create the quakes view (run once)"**: you **must** run this one by hand once. It creates the view that the web app and the queries below use:

```sql
CREATE OR REPLACE VIEW quakedb.quakes AS
SELECT id, magnitude, place, CAST(event_time AS timestamp) AS event_time, ...
FROM (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY id ORDER BY updated DESC) AS rn
  FROM (
    SELECT ... FROM quakedb.raw        -- live data
    UNION ALL
    SELECT ... FROM quakedb.history    -- data since 2015
  )
)
WHERE rn = 1 AND id IS NOT NULL AND magnitude IS NOT NULL
```

Read it from the inside out:
1. **`UNION ALL`** stacks the two tables into one list (same columns in the same order).
2. **`ROW_NUMBER() OVER (PARTITION BY id ORDER BY updated DESC)`**: for each earthquake `id`, numbers its copies from the most recent update (1) to the oldest (2, 3...). Remember that the same earthquake is sent about 12 times (2.1.4), and can be in both `raw` and `history`.
3. **`WHERE rn = 1`** keeps only the latest version of each earthquake. **This removes all duplicates.** It also removes lines with no id or no magnitude.
4. **`CAST(event_time AS timestamp)`** turns the text `"2026-11-26 14:05:12"` into a real date, so you can use `year(event_time)`, sort by date, and so on.

Sorting by `updated` as text works because the format `YYYY-MM-DD HH:MM:SS` sorts in the same order as time.

A **view** stores no data. It is a saved query that acts like a table. Each time you `SELECT` from `quakes`, Athena runs this logic on the current files, so new earthquakes appear automatically.

**Queries 2 to 4** are examples that use the view: count per year (the table on slide 10), top 10 strongest, latest 20.

#### 2.1.9 Outputs

```yaml
Outputs:
  BucketName:
    Value: !Ref DataBucket
  BackfillFunction:
    Description: Run this Lambda ONCE with the Test button to load the history
    Value: !Ref BackfillFunction
  ...
```

Shown in the **Outputs** tab of the stack after creation. They are only information for you (the bucket name, the Lambda to run, and so on). They do not create anything.

---

### 2.2 `2-notebook.yaml`: the SageMaker notebook

The shortest file. It creates **one** resource:

```yaml
Notebook:
  Type: AWS::SageMaker::NotebookInstance
  Properties:
    NotebookInstanceName: quake-notebook
    InstanceType: ml.t3.medium
    VolumeSizeInGB: 5
    RoleArn: !Sub "arn:aws:iam::${AWS::AccountId}:role/${LabRoleName}"
    DirectInternetAccess: Enabled
```

A **SageMaker notebook instance** is a small server managed by AWS with **JupyterLab** already installed. You open it from SageMaker console > Notebooks > **Open JupyterLab**, upload `quake_model.ipynb`, and click Run All.

| Property | Meaning |
|---|---|
| `ml.t3.medium` | 2 vCPU, 4 GB RAM. Enough for a random forest on about 20,000 rows. The `ml.` prefix marks SageMaker instance types. |
| `VolumeSizeInGB: 5` | Disk for the notebook files |
| `RoleArn` | The notebook runs with LabRole permissions, so the Python code can **read from Athena/S3** and **write the trained model to S3 `models/`** without any password or access key in the code |
| `DirectInternetAccess: Enabled` | The notebook can reach the internet. It needs this for `pip install scikit-learn matplotlib` (the install cell added after the problem on slide 15). |

**Important for cost:** a notebook instance is billed **every hour it is running (`InService`)**, even if you are not using it. **Stop** it in the console after use (the template description reminds you). A stopped notebook keeps its files. Deleting the stack deletes the notebook completely.

What the notebook produces (the model as JSON in `s3://quake-data-.../models/`) is then read by the web app. The notebook template and the web app template are not linked in the YAML; they only share the S3 bucket.

---

### 2.3 `3-webapp.yaml`: the web server on EC2

This template creates a Linux server, installs the app on it, starts it, and **waits until the site really answers** before saying `CREATE_COMPLETE`.

#### 2.3.1 Parameters (the form you fill in)

```yaml
AppPassword:
  Type: String
  NoEcho: true
  MinLength: 6
  AllowedPattern: "[A-Za-z0-9]+"
  ConstraintDescription: At least 6 characters, letters and numbers only.
```

| Option | Meaning |
|---|---|
| `NoEcho: true` | The value is shown as `****` in the CloudFormation console and API. Used for the password and the API key. |
| `MinLength`, `AllowedPattern` | CloudFormation **checks the value before starting**. The pattern (a regular expression) only allows letters and numbers. This avoids special characters such as `'` or `$` breaking the bash script later. |
| `ConstraintDescription` | The error message shown when the check fails |

The other parameters:
- **`LlmProvider`**: `AllowedValues: [gemini, groq, bedrock]` makes the console show a **drop-down list**, so a typo is impossible. Bedrock is listed but blocked in AWS Academy (slide 15).
- **`LlmModel`**: the model name, e.g. `gemini-2.5-flash`. **This is the setting to change for the fix on slide 16.** Read trap 4.1 before you change it.
- **`LlmApiKey`**: `NoEcho`, empty by default (Bedrock does not need a key).
- **`InstanceType`**: drop-down between `t3.micro` (1 GB RAM) and `t3.small` (2 GB RAM, recommended because Streamlit + pandas need memory).
- **`LatestAmiId`**:
  ```yaml
  Type: AWS::SSM::Parameter::Value<AWS::EC2::Image::Id>
  Default: /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64
  ```
  An **AMI** is the disk image the server starts from (the operating system). AMI IDs (`ami-0abc...`) are different in every region and change with each update. This special type asks **SSM Parameter Store**, a public AWS "dictionary", for the ID of the **latest Amazon Linux 2023** at deployment time. You never have to look up an AMI ID by hand.

#### 2.3.2 `WebSecurityGroup`: the firewall

```yaml
WebSecurityGroup:
  Type: AWS::EC2::SecurityGroup
  Properties:
    GroupDescription: Earthquake Watch web app - port 8501 (Streamlit)
    SecurityGroupIngress:
      - IpProtocol: tcp
        FromPort: 8501
        ToPort: 8501
        CidrIp: 0.0.0.0/0
```

A **security group** is a firewall around the server. By default **everything incoming is blocked**. This rule opens only **TCP port 8501** (the port Streamlit listens on) to **everyone** (`0.0.0.0/0` means "any IP address"). Port 22 (SSH) is **not** opened, so nobody can log into the server from outside. Outgoing traffic is allowed by default, which the server needs to download packages and call S3, Athena, and the Gemini API.

No VPC (private network) is given, so AWS uses the account's **default VPC**, which gives the server a public IP address.

#### 2.3.3 `WebServer`: the EC2 instance

```yaml
WebServer:
  Type: AWS::EC2::Instance
  CreationPolicy:
    ResourceSignal:
      Count: 1
      Timeout: PT20M
  Properties:
    ImageId: !Ref LatestAmiId
    InstanceType: !Ref InstanceType
    IamInstanceProfile: LabInstanceProfile
    SecurityGroupIds:
      - !GetAtt WebSecurityGroup.GroupId
    BlockDeviceMappings:
      - DeviceName: /dev/xvda
        Ebs:
          VolumeSize: 16
          VolumeType: gp3
    Tags:
      - Key: Name
        Value: quake-webapp
    UserData: ...
```

| Property | Meaning |
|---|---|
| `ImageId` | The operating system (Amazon Linux 2023, see `LatestAmiId`) |
| `IamInstanceProfile: LabInstanceProfile` | The EC2 version of a role. An instance profile is a "holder" that lets a server use a role (here LabRole). The app code can then call S3 and Athena **with no access key written anywhere**: AWS gives the server temporary credentials automatically, and boto3 finds them. |
| `SecurityGroupIds` | Attaches the firewall above. `!GetAtt ...GroupId` also makes CloudFormation create the security group first. |
| `BlockDeviceMappings` | The disk: 16 GB, type `gp3` (standard SSD). The default 8 GB can be too small for Python + pandas + all the libraries. |
| `Tags: Name` | The name shown in the EC2 console list (`quake-webapp`) |
| `UserData` | **The script that runs automatically the first time the server starts** (explained below) |

**`CreationPolicy`: why the stack waits.** Normally, CloudFormation marks an EC2 instance as "done" as soon as the machine is **powered on**, which is long before the app is installed. With `CreationPolicy`, CloudFormation **waits for a signal** (`Count: 1`) sent by the server itself. If no signal arrives within **20 minutes** (`PT20M`, the ISO 8601 notation for a duration: P = period, T = time, 20M = 20 minutes), or if the server sends a "failure" signal, the stack **fails and rolls back**. That is why `CREATE_COMPLETE` really means "the site works", about 6 minutes after you start.

#### 2.3.4 `UserData`: the installation script, line by line

```yaml
UserData:
  Fn::Base64: !Sub |
    #!/bin/bash
    ...
```

- `!Sub |` first **replaces every `${...}`** with its value (`${AWS::Region}` becomes `us-east-1`, `${AppPassword}` becomes your password...).
- `Fn::Base64` then encodes the result, because EC2 requires user data in Base64.
- On the server, a program called **cloud-init** runs this script **as root**, **only on the first boot**.

**Watch out for `${X}` and `$X`.** `!Sub` replaces **every** `${...}` it finds. That is why the bash variables in this script are written **without braces** (`$LLM_KEY`, `$1`, `$i`): CloudFormation leaves them alone, and bash replaces them later. If you ever need a literal `${...}` in bash, write `${!Name}` and `!Sub` will turn it into `${Name}`.

The YAML file indents the script, but the `|` block removes the common indentation, so bash receives the lines starting at column 0. This matters for the heredoc `EOF` markers, which must be at the start of their line.

Now the script itself:

```bash
#!/bin/bash
set -euxo pipefail
```
`#!/bin/bash` says "run this with bash". `set -euxo pipefail` is a safety mode:
- `-e`: stop at the first command that fails
- `-u`: stop if a variable is used without a value
- `-x`: print each command in the log before running it (useful for debugging)
- `-o pipefail`: in `a | b`, an error in `a` also counts as an error

```bash
signal() { /opt/aws/bin/cfn-signal -e "$1" --stack ${AWS::StackName} --resource WebServer --region ${AWS::Region} || true; }
dnf install -y aws-cfn-bootstrap
trap 'signal 1' ERR
```
- Defines a function `signal` that calls **`cfn-signal`**, the small program that sends the signal awaited by `CreationPolicy`. `-e 0` means success and `-e 1` means failure. `--stack` and `--resource` tell CloudFormation which stack and which resource the signal is for.
- `dnf install -y aws-cfn-bootstrap` installs `cfn-signal` (`dnf` is the package installer of Amazon Linux, `-y` answers "yes" automatically).
- `trap 'signal 1' ERR`: if **any** command fails from here on, send the "failure" signal immediately. The stack then fails in a few minutes with a clear error, instead of waiting the full 20 minutes.

```bash
dnf install -y python3.11 python3.11-pip unzip
mkdir -p /opt/quake && cd /opt/quake
aws s3 cp s3://quake-data-${AWS::AccountId}-${AWS::Region}/app/app.zip app.zip --region ${AWS::Region}
rm -rf app && unzip -o app.zip -d app
```
- Installs Python 3.11, pip, and unzip.
- Creates the app folder `/opt/quake`.
- **Downloads `app.zip` from the bucket created by `1-pipeline.yaml`**, in folder `app/`. The bucket name is rebuilt with the same formula. This works thanks to the instance profile (no password). If you forgot to upload `app.zip` (step 7 of the guide), this line fails, `trap` sends the failure signal, and the stack rolls back.
- Unzips into `/opt/quake/app/` (`app.py`, `agent.py`, `data.py`, `logic.py`, `requirements.txt`).

```bash
python3.11 -m venv venv
venv/bin/pip install --upgrade pip
venv/bin/pip install -r app/requirements.txt
```
Creates a **virtual environment** (a private copy of Python for this app, so its libraries do not mix with the system's) and installs the libraries listed in `requirements.txt` (Streamlit, boto3...). This is the slowest step.

```bash
LLM_KEY=$(printf '%s' '${LlmApiKey}' | tr -d '[:space:]')
```
Takes the API key and **removes every space and line break** (`tr -d '[:space:]'`). When you copy a key from a web page, a space or newline often comes with it and makes the key invalid.

```bash
cat > /opt/quake/app.env <<EOF
AWS_REGION=${AWS::Region}
BUCKET=quake-data-${AWS::AccountId}-${AWS::Region}
ATHENA_WORKGROUP=quake-workgroup
LLM_PROVIDER=${LlmProvider}
LLM_MODEL=${LlmModel}
LLM_API_KEY=$LLM_KEY
APP_PASSWORD=${AppPassword}
EOF
chmod 600 /opt/quake/app.env
```
- `cat > file <<EOF ... EOF` (a "heredoc") writes all the lines between the two `EOF` markers into the file `/opt/quake/app.env`.
- This file holds the app **settings**: region, bucket, workgroup, which LLM to use, the key, and the password. The Python code reads them as environment variables. This is the bridge between the CloudFormation parameters and the app.
- `chmod 600`: only root can read the file, because it contains secrets.

```bash
cat > /etc/systemd/system/quake.service <<'EOF'
[Unit]
Description=Earthquake Watch web app
After=network-online.target
[Service]
WorkingDirectory=/opt/quake/app
EnvironmentFile=/opt/quake/app.env
ExecStart=/opt/quake/venv/bin/streamlit run app.py --server.port 8501 --server.address 0.0.0.0 --server.headless true --browser.gatherUsageStats false
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
EOF
```
This creates a **systemd service**. systemd is the Linux program that starts and watches background programs. Thanks to it, the app:
- starts **after the network is ready** (`After=network-online.target`),
- loads its settings from `app.env` (`EnvironmentFile`),
- runs Streamlit on port **8501**, listening on **all network addresses** (`0.0.0.0`, needed for outside visitors), with no browser to open (`headless`) and no usage statistics sent,
- **restarts automatically** 5 seconds after a crash (`Restart=always`, `RestartSec=5`),
- starts again **automatically when the server reboots** (`WantedBy=multi-user.target`).

Here `<<'EOF'` has **quotes**, unlike the previous heredoc. Quotes mean "write the text exactly as it is, replace no `$` variable". In the first heredoc there were no quotes because we **wanted** `$LLM_KEY` replaced by its value.

```bash
systemctl daemon-reload
systemctl enable --now quake
```
`daemon-reload` makes systemd read the new service file. `enable --now` turns on start-at-boot **and** starts the app now.

```bash
for i in $(seq 1 60); do
  if curl -sf http://localhost:8501/_stcore/health; then signal 0; exit 0; fi
  sleep 5
done
signal 1
```
**The health check.** Up to 60 times, every 5 seconds (5 minutes in total), the server asks itself "does Streamlit answer?" (`/_stcore/health` is a built-in Streamlit address that returns `ok`). `curl -sf` stays silent and fails if the answer is not OK.
- As soon as it answers, `signal 0` tells CloudFormation "success", and the stack becomes `CREATE_COMPLETE`.
- If it never answers, `signal 1` tells it "failure", and the stack rolls back.

#### 2.3.5 Outputs

```yaml
AppURL:
  Value: !Sub "http://${WebServer.PublicDnsName}:8501"
```
Inside `!Sub`, `${Resource.Attribute}` works like `!GetAtt`. This builds the address to open in your browser, e.g. `http://ec2-3-91-12-34.compute-1.amazonaws.com:8501`. This address **changes if you stop and start the server**, because AWS gives a new public IP. Look at the Outputs tab, or the EC2 console, again after a restart.

#### 2.3.6 `webapp-userdata.sh` (the manual version)

`webapp-userdata.sh` is **not used by the templates**. It is the same installation done by hand: you create an EC2 instance in the console and paste the script into **User data**. Compared with `3-webapp.yaml`, it:
- finds the account number by asking the **instance metadata service** (`169.254.169.254`, a special address that every EC2 server can call to learn about itself), because there is no `${AWS::AccountId}` outside CloudFormation;
- writes the secrets directly into the systemd file (readable by any user on the server), instead of a `chmod 600` file;
- sends no signal (there is no stack to wait).

`3-webapp.yaml` is the better version. Keep the `.sh` only as a backup plan.

---

## Part 3: How the three templates connect

The templates do not reference each other in YAML (no `Export` / `ImportValue`). They are connected by **names that are rebuilt the same way** and by **files in S3**:

```
1-pipeline.yaml ───creates───> bucket  quake-data-<account>-<region>
                ───creates───> Athena workgroup  quake-workgroup,  Glue database  quakedb
                                   ▲              ▲
2-notebook.yaml (notebook) ──writes model──> models/    │
                                   │              │
You ──upload app.zip──────────> app/               │
                                   │              │
3-webapp.yaml (EC2) ──downloads app/app.zip, reads models/, queries quake-workgroup
```

So the **order matters**:

1. **Deploy `1-pipeline.yaml`**, then run the **backfill** Lambda once (Test button), then run **saved query 1** in Athena to create the `quakes` view.
2. **Deploy `2-notebook.yaml`**, run `quake_model.ipynb` (the model goes to `models/`), then **stop the notebook**.
3. **Upload `app.zip`** to the bucket, in folder `app/` (do not unzip it).
4. **Deploy `3-webapp.yaml`**, then open the `AppURL` output.

To deploy from the console: CloudFormation > **Create stack** > **With new resources** > **Upload a template file**, choose the YAML, give a stack name, fill in the parameters, then Next until **Submit**. The same can be done from CloudShell:

```powershell
aws cloudformation deploy --template-file 1-pipeline.yaml --stack-name quake-pipeline
```

---

## Part 4: Traps worth knowing (and good questions for the final presentation)

### 4.1 Changing the LLM model (the fix on slide 16)

If you do **Update stack** on `3-webapp.yaml` and only change `LlmModel`, it will **look** like it worked but **the app will keep the old model**. The reason:
- The new value changes the `UserData`. For an EC2 instance, CloudFormation applies that by **stopping and starting** the same server.
- But cloud-init runs the user data script **only on the first boot**. So `app.env` is never rewritten, and the app keeps `gemini-2.5-flash`.
- The stop/start also gives the server a **new address**.

Two ways that do work:
- **Simplest:** **delete the `3-webapp` stack and create it again** with the new `LlmModel`. About 6 to 10 minutes, and the data is not affected (it is in S3).
- **Without recreating:** connect to the server (EC2 console > Connect > **Session Manager** or EC2 Instance Connect, if your lab allows it), edit `LLM_MODEL=` in `/opt/quake/app.env`, then run `sudo systemctl restart quake`. CloudFormation will not know about this change.

### 4.2 Deleting the pipeline stack fails if the bucket is not empty

CloudFormation **refuses to delete an S3 bucket that contains files**, so deleting `1-pipeline` ends in `DELETE_FAILED`. Before deleting, empty the bucket (S3 console > select the bucket > **Empty**), then delete the stack. Delete the stacks in **reverse order**: 3, then 2, then 1.

Also **disable or delete before the end** anything that keeps running: the ingestion Lambda (every 5 minutes), the notebook (billed per hour), and the EC2 server (billed per hour).

### 4.3 Security points a teacher might ask about

- **`NoEcho` does not hide everything.** It hides the values in CloudFormation, but `!Sub` puts the password and API key **inside the UserData**, and anyone with EC2 console access can read the user data (Instance > Actions > Instance settings > Edit user data). In a real project, you would store secrets in **AWS Secrets Manager** or **SSM Parameter Store** and have the server read them at start-up.
- **HTTP, not HTTPS.** The app is served on plain `http://`, so the password travels unencrypted. A real deployment would add a load balancer with an HTTPS certificate in front of it.
- **`0.0.0.0/0`** opens the port to the whole internet. Only the app password protects the site. You could limit `CidrIp` to your own IP address (`x.x.x.x/32`).
- **LabRole is very broad.** That is a limit of AWS Academy. In real life, one small role per service (least privilege).

### 4.4 Quick reference: where to look when something fails

| Symptom | Where to look |
|---|---|
| Stack is `ROLLBACK_COMPLETE` | CloudFormation > stack > **Events** tab: the first red `CREATE_FAILED` line gives the reason |
| No new data in `raw/` | Lambda `quake-ingestion` > **Monitor** > View CloudWatch logs; check the EventBridge rule is Enabled |
| Athena says table/view not found | Did you run saved query 1? Is the workgroup set to `quake-workgroup` and the database to `quakedb`? |
| Web stack fails after a few minutes | The user data log on the server: `/var/log/cloud-init-output.log`. Often `app.zip` is missing from `app/`. |
| Site does not open | Use the **current** `AppURL` (it changes after stop/start) and `http://`, not `https://` |
