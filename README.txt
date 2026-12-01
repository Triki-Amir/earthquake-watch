EARTHQUAKE WATCH - project files (follow the guide step by step)

1-pipeline.yaml     Step 3  CloudFormation: S3, Firehose, Lambdas, Glue tables, Athena
2-notebook.yaml     Step 6  CloudFormation: SageMaker notebook (STOP it after use)
quake_model.ipynb   Step 6  Notebook to upload in JupyterLab, then Run All
app.zip             Step 7  The web app. Upload it to S3 in the folder app/ (do NOT unzip it)
3-webapp.yaml       Step 7  CloudFormation: EC2 server that runs the web app
