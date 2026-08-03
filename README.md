# order-platform-gitops

Desired state for the [`order-platform`](../order-platform) application.
**Argo CD reads this repository; nobody deploys by hand.**

## Why a separate repository

The application pipeline *writes* here (it bumps an image tag) and Argo CD
*reads* here. If this lived in the app repo, that write would re-trigger the
app pipeline, which would write again — an infinite loop. Splitting code from
desired state is the standard GitOps arrangement and it also means the
deployment history is a clean, reviewable log of what actually shipped.

## One branch per environment

```
dev   ──A──B──C──D──E      order-platform-dev  tracks dev   · auto-sync
prod  ──A──B               order-platform-prod tracks prod  · manual sync
```

`dev` is the default branch. Everything lands here first: CI's image-tag bumps,
chart changes, Argo CD manifests. `prod` is **only ever fast-forwarded from
`dev`** and never committed to directly, which buys two things:

```powershell
git log --oneline prod..dev     # exactly what is waiting to be promoted
git merge --ff-only <sha>       # refuses if prod ever diverged
```

The usual objection to branch-per-environment is that the branches drift apart
until nobody dares merge. `--ff-only` removes that failure mode by construction:
`prod` is always a strict ancestor of `dev`, so there is no third state for them
to disagree about. What you give up is the ability to hotfix prod without going
through dev — which is the trade being made deliberately, not overlooked.

Because prod's content is a prefix of dev's, the environments cannot differ by
branch content. They differ by which values file the Application reads. **The
branch decides when, the values file decides what.**

## Layout

```
charts/order-platform/     one chart, three workloads (api, web, postgres)
  values.yaml              defaults
  values-dev.yaml          1 replica, debug logging      → read on the dev branch
  values-prod.yaml         2 replicas, HPA, tight limits → read on the prod branch
argocd/
  project.yaml             AppProject with source/destination allow-lists
  app-dev.yaml             namespace order-dev  — targetRevision dev,  automated + self-heal
  app-prod.yaml            namespace order-prod — targetRevision prod, manual sync
```

Both branches carry both values files and the whole `argocd/` directory. That
duplication is a consequence of fast-forward-only promotion, not an oversight —
the Application manifests are bootstrap input applied with `kubectl`, not
something Argo CD syncs, so having them on both branches costs nothing.

## Promotion to production

`order-dev` syncs automatically the moment CI pushes a new image tag to `dev`.

`order-prod` does not. Promotion is three steps:

```powershell
# 1. On dev — a reviewed commit copying the image tags across. This cannot live
#    on the prod branch without breaking fast-forward-only promotion.
git switch dev
yq -i '.api.image.tag = "main-a1b2c3d"' charts/order-platform/values-prod.yaml
yq -i '.web.image.tag = "main-a1b2c3d"' charts/order-platform/values-prod.yaml
git commit -am 'promote(prod): main-a1b2c3d' && git push

# 2. Fast-forward prod to THAT commit. Name the SHA, not `dev` — merging the
#    branch takes everything after it too, including chart changes nobody meant
#    to promote. A branch that only fast-forwards can still fast-forward too far.
git switch prod
git merge --ff-only <sha> && git push

# 3. Sync by hand in Argo CD, then record what actually came up.
pwsh ../order-platform/scripts/tag-deployment.ps1 -Env prod -Version v0.3.0 -Push
```

That manual sync *is* the release gate — the same shape as a change-approval
process, minus the ticketing system.

## Deployment tags

A deployment tag is cut **after** Argo CD reports the revision Synced and
Healthy, never at the moment CI pushes. Those differ every time a sync fails, an
image will not pull, or a pod crash-loops — all of which have happened here — and
a tag applied at push time would claim a release that never ran.

`scripts/tag-deployment.ps1` in the application repository reads
`status.sync.revision` off the Application, refuses unless sync **and** health
both pass, and writes an annotated tag recording the image tags, the revision,
and when it was observed healthy.

```
v0.3.0             production releases, versioned by a person
dev-2026.08.03-1   dev deployments, generated — nobody is choosing anything
```

A failed rollout produces no tag. `git tag` stays a record of what ran rather
than of what was attempted.

## Image tags

Tags are `<branch>-<short-sha>`. `latest` is never used: it cannot be pinned, so
it makes a Git commit a dishonest record of what is running.
