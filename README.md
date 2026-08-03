# order-platform-gitops

Desired state for the [`order-platform`](../order-platform) application.
**Argo CD reads this repository; nobody deploys by hand.**

## Why a separate repository

The application pipeline *writes* here (it bumps an image tag) and Argo CD
*reads* here. If this lived in the app repo, that write would re-trigger the
app pipeline, which would write again — an infinite loop. Splitting code from
desired state is the standard GitOps arrangement and it also means the
deployment history is a clean, reviewable log of what actually shipped.

## Layout

```
charts/order-platform/     one chart, three workloads (api, web, postgres)
  values.yaml              defaults
  values-dev.yaml          1 replica, debug logging      → auto-synced
  values-prod.yaml         2 replicas, HPA, tight limits → manual sync
argocd/
  project.yaml             AppProject with source/destination allow-lists
  app-dev.yaml             namespace order-dev  — automated sync + self-heal
  app-prod.yaml            namespace order-prod — manual sync
```

## Promotion to production

`order-dev` syncs automatically the moment CI pushes a new image tag.

`order-prod` does not. Promotion is a pull request that copies the tag from
`values-dev.yaml` into `values-prod.yaml`; after it merges, the sync is
triggered by hand in Argo CD. That manual step *is* the release gate — the same
shape as a change-approval process, minus the ticketing system.

## Image tags

Tags are `<branch>-<short-sha>`. `latest` is never used: it cannot be pinned, so
it makes a Git commit a dishonest record of what is running.
