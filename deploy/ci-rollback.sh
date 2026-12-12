#!/usr/bin/env bash
set -euo pipefail
exec /bin/bash /usr/local/sbin/eqourse-hrms-ci-deploy "${1:?Expected a full commit SHA}" rollback
