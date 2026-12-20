# Security Notes and Secrets Handling

## Secrets management
- Docker Hub credentials (DOCKERHUB_USERNAME, DOCKERHUB_TOKEN) and the
  database password (DB_PASSWORD) are stored as GitHub Actions repository
  secrets, never committed to the repo.
- The Postgres password is injected into the cluster as a Kubernetes Secret
  at deploy time via helm upgrade --set postgres.password=secrets.DB_PASSWORD.
  values.yaml holds an empty placeholder (password: ""), not a real value.
- Known gap: an early commit contained a hard-coded placeholder password
  (changeme123) in values.yaml, before the GitHub Secrets flow was set up.
  It has since been removed from the working tree and rotated - the live
  Postgres instance now uses a different password sourced only from
  DB_PASSWORD. The old value remains visible in git history; given the
  project timeline, history was not rewritten, but no credential currently
  in use matches that value.
- Grafana's admin password is set via --set grafana.adminPassword at
  Helm install time and is not committed. For a longer-lived deployment this
  should move to a Kubernetes Secret referenced by the Helm chart instead of
  a CLI flag.

## RBAC
- The cluster uses k3s's default service accounts for application pods.
- The kube-prometheus-stack Helm chart installs its own Operator-managed
  ClusterRoles and ClusterRoleBindings, scoped to monitoring resources only.
- Recommended next step: create a dedicated, least-privilege
  ServiceAccount for the GitHub Actions self-hosted runner's deploy step,
  rather than relying on the default cluster-admin kubeconfig context.

## Network
- Single-node k3s cluster; all pods currently share the default namespace
  network with no NetworkPolicies applied.
- Recommended next step: apply a default-deny NetworkPolicy in the
  default namespace, with an explicit allow rule from handson-app to
  handson-app-postgres on port 5432, and from the Traefik ingress to
  handson-app on port 3000.

## Image scanning
- Images are built from node:20-alpine and tagged by Git commit SHA
  (somanathks/handson-app:sha) in addition to latest, so every deploy
  is traceable and can be rolled back precisely.
- No vulnerability scanning is currently wired into CI.
- Recommended next step: add a Trivy scan step (aquasecurity/trivy-action)
  after the build step in .github/workflows/deploy.yml, failing the build
  on HIGH/CRITICAL findings. Not implemented here due to time constraints.

## Self-hosted runner risk (public repo)
- This repository is public, and the GitHub Actions deploy job runs on a
  self-hosted runner (the project's own VM), not a GitHub-hosted runner.
  GitHub's own documentation warns this is risky on public repos, since a
  malicious fork or PR could potentially execute code on the runner.
- Mitigation applied: the runner only executes the deploy job, which is
  gated behind needs: build-and-push and only triggers on pushes to main
  (not on pull requests from forks), reducing exposure.
- Recommended next step: in Settings, Actions, General, set
  "Require approval for all outside collaborators" for workflow runs, or
  switch the repo to private if broader exposure is a concern.

## Summary of what is and isn't done
| Area | Status |
|---|---|
| Secrets out of repo | Done (current state); historical commit noted above |
| RBAC least-privilege | Default service accounts; improvement identified |
| Network segmentation | Not implemented; NetworkPolicy plan documented |
| Image scanning | Not implemented; Trivy plan documented |
| Runner exposure (public repo) | Noted; mitigation and recommended setting documented |
