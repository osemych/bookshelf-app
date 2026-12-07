#! /bin/bash
# Copyright 2022 Oleksandr Semych
#
# Copyright 2015 Google Inc.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# This file has been modified by Oleksandr Semych to add support for
# Debian 11 (as Debian 9 has reached its LTS support) and Python 3.x installation
# Optimized deployment time by removing man-db package as it's update takes 
# lng time during apt update and apt install
#
# Updated in 2026 for Debian 12 / Python 3.11: Ops Agent instead of the legacy
# google-fluentd Logging agent, code is cloned from GitHub instead of Cloud
# Source Repositories (closed to new customers since June 2024), python3 -m venv
# instead of pip-installed virtualenv (Debian 12 does not allow system pip).

# [START startup]
set -v

# Talk to the metadata server to get the project id
PROJECTID=$(curl -s "http://metadata.google.internal/computeMetadata/v1/project/project-id" -H "Metadata-Flavor: Google")

# Git repository and branch with the application code. deploy.sh passes them
# as instance metadata (repo-url, repo-branch).
REPO_URL=$(curl -sf "http://metadata.google.internal/computeMetadata/v1/instance/attributes/repo-url" -H "Metadata-Flavor: Google")
REPO_BRANCH=$(curl -sf "http://metadata.google.internal/computeMetadata/v1/instance/attributes/repo-branch" -H "Metadata-Flavor: Google" || echo steps)

# Install the Ops Agent. It picks up the application logs from syslog.
# [START logging]
curl -sSO https://dl.google.com/cloudagents/add-google-cloud-ops-agent-repo.sh
bash add-google-cloud-ops-agent-repo.sh --also-install
# [END logging]

# Remove man-db to optimize apt update and apt install execution times
apt-get remove -y --purge man-db
# Install dependencies from apt
apt-get update
apt-get install -yq \
    git build-essential supervisor python3 python3-dev python3-venv libffi-dev \
    libssl-dev rsyslog

# Create a pythonapp user. The application will run as this user.
useradd -m -d /home/pythonapp pythonapp

# Get the source code from GitHub (the repository must be public).
# git requires $HOME and it's not set during the startup script.
export HOME=/root
git clone -b "$REPO_BRANCH" "$REPO_URL" /opt/app

# Install app dependencies into a virtual environment
python3 -m venv /opt/app/gce/env
/opt/app/gce/env/bin/pip install --upgrade pip
/opt/app/gce/env/bin/pip install -r /opt/app/gce/requirements.txt

# Make sure the pythonapp user owns the application code
chown -R pythonapp:pythonapp /opt/app

# Configure supervisor to start gunicorn inside of our virtualenv and run the
# application.
cat >/etc/supervisor/conf.d/python-app.conf << EOF
[program:pythonapp]
directory=/opt/app/gce
command=/opt/app/gce/env/bin/honcho start -f ./procfile worker bookshelf
autostart=true
autorestart=true
user=pythonapp
# Environment variables ensure that the application runs inside of the
# configured virtualenv.
environment=VIRTUAL_ENV="/opt/app/gce/env",PATH="/opt/app/gce/env/bin",\
    HOME="/home/pythonapp",USER="pythonapp"
stdout_logfile=syslog
stderr_logfile=syslog
EOF

supervisorctl reread
supervisorctl update

# Application should now be running under supervisor
# [END startup]
