#!/bin/bash
# Earthquake Watch - start-up script for the EC2 web server (paste it in "User data").
# ====== EDIT ONLY THESE 4 LINES (letters, numbers, - and _ only, no spaces) ======
APP_PASSWORD="Quake2026"
LLM_PROVIDER="gemini"
LLM_MODEL="gemini-2.5-flash"
LLM_API_KEY="PASTE_YOUR_GEMINI_KEY_HERE"
# ==================================================================================
set -euxo pipefail
REGION=us-east-1
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
ACCOUNT=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/dynamic/instance-identity/document | python3 -c 'import json,sys; print(json.load(sys.stdin)["accountId"])')
BUCKET="quake-data-$ACCOUNT-$REGION"

dnf install -y python3.11 python3.11-pip unzip
mkdir -p /opt/quake && cd /opt/quake
aws s3 cp "s3://$BUCKET/app/app.zip" app.zip --region "$REGION"
rm -rf app && unzip -o app.zip -d app
python3.11 -m venv venv
venv/bin/pip install --upgrade pip
venv/bin/pip install -r app/requirements.txt

cat > /etc/systemd/system/quake.service <<EOF
[Unit]
Description=Earthquake Watch web app
After=network-online.target
[Service]
WorkingDirectory=/opt/quake/app
Environment=AWS_REGION=$REGION
Environment=BUCKET=$BUCKET
Environment=ATHENA_WORKGROUP=quake-workgroup
Environment=LLM_PROVIDER=$LLM_PROVIDER
Environment=LLM_MODEL=$LLM_MODEL
Environment=LLM_API_KEY=$LLM_API_KEY
Environment=APP_PASSWORD=$APP_PASSWORD
ExecStart=/opt/quake/venv/bin/streamlit run app.py --server.port 8501 --server.address 0.0.0.0 --server.headless true --browser.gatherUsageStats false
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now quake
echo "EARTHQUAKE WATCH IS READY on port 8501"
