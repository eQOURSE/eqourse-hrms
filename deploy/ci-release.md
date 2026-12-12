# Web release branches

The web/API repository is `eQOURSE/eqourse-hrms`. Promote by pull request from
`develop` to `staging` to `production`. Staging runs PostgreSQL and Docker checks
in GitHub Actions. It has no separate EC2 deployment. Keep mobile-facing API changes
backward-compatible, release the API first, then promote the matching mobile change.

Before enabling production automation, reconcile both live service images and the
host checkout with a reviewed Git release. The current EC2 checkout and the two
running service images have different release histories. Recover and review the
actual web and scheduler changes, and rehearse the first Git-based release and
rollback with the site's existing configuration. Confirm the backup service can
create a restorable encrypted backup. Record the reviewed commit and exact Docker
image IDs on one line in `/etc/horilla/ci-release-baseline` in this order:
commit SHA, web image ID, scheduler image ID. The release script refuses to
change production if the recorded baseline differs from the running services.

Install the reviewed `deploy/ci-deploy.sh` as root-owned
`/usr/local/sbin/eqourse-hrms-ci-deploy`. Register the two command documents in
this directory as `EqourseHrmsDeploy` and `EqourseHrmsRollback`. The GitHub role
must use OIDC with audience `sts.amazonaws.com` and the exact subject for
`eQOURSE/eqourse-hrms` and its `production` environment. Grant command execution
only against these documents and the HRMS host, plus command status reads. Use the
production branch restriction in the GitHub environment.

Set `AWS_DEPLOY_ROLE_ARN` as an environment secret and configure environment
variables `AWS_REGION`, `EC2_INSTANCE_ID`, `WEB_DEPLOY_SSM_DOCUMENT`, and
`WEB_ROLLBACK_SSM_DOCUMENT`. Once the baseline and access are verified, set
the repository variable `WEB_PRODUCTION_ENABLED=true`. A successful deployment
creates an annotated `web-prod-YYYYMMDD-HHMM-<sha>` tag. Retries use the same
tag for the same commit. The rollback workflow accepts a verified release tag.

Git tags identify source versions. The backup service covers data and media.
The automatic failure path restores both previous service images and leaves
applied migrations in place. Keep schema changes compatible with the previous
release. Rehearse database recovery separately for changes that require it.
